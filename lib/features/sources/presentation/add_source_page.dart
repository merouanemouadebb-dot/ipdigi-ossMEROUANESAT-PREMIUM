import 'package:flutter/material.dart';

class AddSourcePage extends StatelessWidget {
  const AddSourcePage({super.key});

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      backgroundColor: Colors.black,
      body: Center(
        child: Text(
          'Subscriptions are managed by MEROUANESAT',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: Color(0xFFD4AF37),
            fontSize: 20,
          ),
        ),
      ),
    );
  }
}
