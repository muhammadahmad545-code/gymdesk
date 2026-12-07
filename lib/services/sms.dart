import 'package:flutter/services.dart';

import 'contact.dart';

enum SmsStatus { granted, denied, unsupported }

/// Sends SMS from the phone's own SIM, automatically, one after another (MainActivity's channel).
abstract final class Sms {
  static const _channel = MethodChannel('dev.basalt.gymdesk/quick');

  static Future<SmsStatus> status() async {
    try {
      return switch (await _channel.invokeMethod<String>('smsStatus')) {
        'granted' => SmsStatus.granted,
        'denied' => SmsStatus.denied,
        _ => SmsStatus.unsupported,
      };
    } catch (_) {
      return SmsStatus.unsupported;
    }
  }

  /// Asks Android for the SMS permission. Returns whether it was granted.
  static Future<bool> request() async {
    try {
      return await _channel.invokeMethod<bool>('requestSms') ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Sends one message. Returns null when sent, otherwise a short reason.
  static Future<String?> send({required String phone, required String countryCode, required String text}) async {
    final number = Contact.whatsAppNumber(phone, countryCode);
    if (number.isEmpty) return 'No phone number';
    try {
      return await _channel.invokeMethod<String>('sendSms', {'phone': '+$number', 'text': text});
    } catch (e) {
      return 'Could not send';
    }
  }
}
