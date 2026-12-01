import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class ActivationPage extends StatelessWidget {
  final String deviceId;
  final String status;
  final VoidCallback onRefresh;

  const ActivationPage({
    super.key,
    required this.deviceId,
    required this.status,
    required this.onRefresh,
  });

  @override
  Widget build(BuildContext context) {
    const gold = Color(0xFFD4AF37);

    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.verified_user_outlined,
                  color: gold,
                  size: 70,
                ),
                const SizedBox(height: 24),
                const Text(
                  'MEROUANESAT PREMIUM',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: gold,
                    fontSize: 24,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 30),
                const Text(
                  'DEVICE ID',
                  style: TextStyle(color: Colors.white70),
                ),
                const SizedBox(height: 12),
                SelectableText(
                  deviceId,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: gold,
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 16),
                TextButton.icon(
                  onPressed: deviceId.isEmpty ? null : () {
                    Clipboard.setData(
                      ClipboardData(text: deviceId),
                    );
                  },
                  icon: const Icon(Icons.copy, color: gold),
                  label: const Text(
                    'COPY ID',
                    style: TextStyle(color: gold),
                  ),
                ),
                const SizedBox(height: 24),
                Text(
                  status,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white),
                ),
                const SizedBox(height: 24),
                ElevatedButton.icon(
                  autofocus: true,
                  onPressed: onRefresh,
                  icon: const Icon(Icons.refresh),
                  label: const Text('CHECK ACTIVATION'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: gold,
                    foregroundColor: Colors.black,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
