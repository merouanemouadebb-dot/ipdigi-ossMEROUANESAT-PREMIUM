import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/sources/domain/source.dart';
import '../../features/sources/providers/sources_provider.dart';
import 'activation_service.dart';
import 'activation_page.dart';

class ActivationGate extends ConsumerStatefulWidget {
  final Widget child;
  final bool isTv;

  const ActivationGate({
    super.key,
    required this.child,
    required this.isTv,
  });

  @override
  ConsumerState<ActivationGate> createState() =>
      _ActivationGateState();
}

class _ActivationGateState
    extends ConsumerState<ActivationGate> {
  final service = ActivationService();
  Timer? timer;
  String id = '';
  String message = 'Waiting for activation...';
  bool active = false;
  bool busy = false;
  bool registered = false;

  @override
  void initState() {
    super.initState();
    unawaited(check());
    timer = Timer.periodic(
      const Duration(seconds: 15),
      (_) => unawaited(check()),
    );
  }

  Future<void> check() async {
    if (busy || !mounted) return;
    busy = true;

    try {
      final deviceId = await service.deviceId();
      if (!mounted) return;
      if (id != deviceId) setState(() => id = deviceId);

      // A successful device-status already authenticates the registered
      // device. Only register if the server cannot authenticate it yet.
      // A blocked device still has to pass the same server-side status check.
      Map<String, dynamic> result;
      final authClock = Stopwatch()..start();
      try {
        result = await service.status();
        registered = true;
      } on DioException catch (e) {
        if (registered || e.response?.statusCode != 403) rethrow;
        if (!mounted) return;
        await service.register(isTv: widget.isTv);
        if (!mounted) return;
        registered = true;
        result = await service.status();
      }
      debugPrint('[FAST_START] activation status: ${authClock.elapsedMilliseconds} ms');
      if (!mounted) return;

      if (result['status'] != 'active') {
        setState(() {
          active = false;
          message = 'Waiting for activation...';
        });
        return;
      }

      final servers = result['servers'] as List? ?? [];
      final repo = ref.read(sourceRepositoryProvider);
      final existing = await repo.listSources();
      final wanted = <IptvSource>[];

      for (final server in servers) {
        final c = Map<String, dynamic>.from(
          server['credentials'] as Map,
        );
        final sid = server['id'] as String;
        final name = server['server_name'] as String;

        if (server['server_type'] == 'xtream') {
          wanted.add(XtreamSource(
            id: sid,
            name: name,
            createdAt: DateTime.now(),
            url: c['url'] as String,
            username: c['username'] as String,
            password: c['password'] as String,
          ));
        } else if (server['server_type'] == 'm3u') {
          wanted.add(M3uSource(
            id: sid,
            name: name,
            createdAt: DateTime.now(),
            urlOrPath: (c['urlOrPath'] ?? c['url']) as String,
            epgUrl: c['epgUrl'] as String?,
          ));
        }
      }

      if (!mounted) return;
      final notifier = ref.read(sourcesProvider.notifier);
      final ids = wanted.map((s) => s.id).toSet();

      for (final old in existing) {
        if (!ids.contains(old.id)) {
          await notifier.removeSource(old.id);
        }
      }

      for (final source in wanted) {
        final unchanged = existing.any((old) =>
          old.id == source.id &&
          old.kind == source.kind &&
          old.name == source.name &&
          old.configJsonString() == source.configJsonString()
        );

        if (!unchanged) {
          await notifier.addSource(source);
        }
      }

      if (!mounted) return;
      final nextActive = wanted.isNotEmpty;
      if (active != nextActive || message != 'Waiting for server...') {
        setState(() {
          active = nextActive;
          message = 'Waiting for server...';
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          active = false;
          message = 'Connection or activation error. Retry.';
        });
      }
    } finally {
      busy = false;
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (active) return widget.child;

    return ActivationPage(
      deviceId: id,
      status: message,
      onRefresh: () => unawaited(check()),
    );
  }
}
