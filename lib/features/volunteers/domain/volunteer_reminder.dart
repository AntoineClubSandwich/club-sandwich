import 'package:club_sandwich/features/concerts/domain/concert.dart';
import 'package:club_sandwich/features/volunteers/domain/concert_volunteer_application.dart';

enum VolunteerReminderReason {
  noReply('Pas encore de réponse à la maraude'),
  pendingConfirmation('Place à confirmer');

  const VolunteerReminderReason(this.label);
  final String label;
}

VolunteerReminderReason? volunteerReminderReason(
  Concert concert,
  ConcertVolunteerSectionData section,
  String userId,
) {
  if (!section.isAdmin ||
      section.unavailableVolunteers.any((entry) => entry.userId == userId)) {
    return null;
  }

  final application = section.applications
      .where((entry) => entry.userId == userId)
      .firstOrNull;
  if (application == null && concert.maraudeStatus == MaraudeStatus.open) {
    return VolunteerReminderReason.noReply;
  }
  if (application?.status == ConcertVolunteerStatus.selected &&
      application?.confirmationStatus == VolunteerConfirmationStatus.pending) {
    return VolunteerReminderReason.pendingConfirmation;
  }
  return null;
}

Uri? volunteerWhatsAppLink(String? phone, String message) {
  if (phone == null) return null;
  final compact = phone
      .replaceFirst(RegExp(r'^\s*(\+33|0033|33)\s*\(0\)'), r'+33')
      .replaceAll(RegExp(r'[\s().\-]'), '');
  if (!RegExp(r'^\+?\d+$').hasMatch(compact)) return null;

  final number = switch (compact) {
    final value when value.startsWith('+') => value.substring(1),
    final value when value.startsWith('00') => value.substring(2),
    final value when RegExp(r'^0[1-9]\d{8}$').hasMatch(value) =>
      '33${value.substring(1)}',
    final value when RegExp(r'^33[1-9]\d{8}$').hasMatch(value) => value,
    _ => '',
  };
  if (!RegExp(r'^[1-9]\d{6,14}$').hasMatch(number)) return null;
  return Uri.https(
    'wa.me',
    '/$number',
  ).replace(query: 'text=${Uri.encodeComponent(message)}');
}
