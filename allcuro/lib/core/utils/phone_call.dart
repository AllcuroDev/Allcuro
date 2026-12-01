import 'package:url_launcher/url_launcher.dart';

/// `tel:` URI for a display number like "+91 80 1234 5678" (keeps + and digits).
Uri telUri(String number) {
  final cleaned = number.replaceAll(RegExp(r'[^0-9+]'), '');
  return Uri(scheme: 'tel', path: cleaned);
}

/// Opens the phone dialer. Returns false when the device can't place calls.
Future<bool> callNumber(String number) async {
  try {
    return await launchUrl(telUri(number), mode: LaunchMode.externalApplication);
  } catch (_) {
    return false;
  }
}
