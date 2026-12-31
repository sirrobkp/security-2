import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../providers/app_state.dart';
import '../../widgets/phone_number_manager.dart';

/// The same contact list shown in Settings, on its own page.
class EmergencyContactsScreen extends StatelessWidget {
  const EmergencyContactsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    return Scaffold(
      appBar: AppBar(title: const Text('Emergency Contacts'), backgroundColor: const Color(0xFF0a0e1a)),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: PhoneNumberManager(
            phoneNumbers: appState.phoneNumbers,
            onAdd: (phone) => appState.addPhoneNumber(phone),
            onRemove: (id) => appState.removePhoneNumber(id),
            onSetPrimary: (id) => appState.setPrimaryNumber(id),
          ),
        ),
      ),
    );
  }
}
