import 'state.dart';

/// Normalize a pasted Indian number without ever truncating subscriber digits.
String? peerMobileNumber(String input) {
  var number = input.trim().replaceAll(RegExp(r'[\s()-]'), '');
  if (number.startsWith('+91')) {
    number = number.substring(3);
  } else if (number.length == 12 && number.startsWith('91')) {
    number = number.substring(2);
  }
  return validPhone(number) ? number : null;
}
