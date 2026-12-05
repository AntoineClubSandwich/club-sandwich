import 'package:club_sandwich/features/concerts/domain/concert.dart';
import 'package:club_sandwich/features/volunteers/domain/concert_volunteer_application.dart';

bool volunteerHasNotResponded(
  Concert concert,
  ConcertVolunteerSectionData section,
  String userId,
) =>
    section.isAdmin &&
    concert.maraudeStatus == MaraudeStatus.open &&
    !section.unavailableVolunteers.any((entry) => entry.userId == userId) &&
    !section.applications.any((entry) => entry.userId == userId);

bool canRemindForConcert(Concert concert, DateTime now) =>
    !concert.date.isBefore(DateTime(now.year, now.month, now.day)) &&
    (concert.maraudeStatus == MaraudeStatus.open ||
        concert.maraudeStatus == MaraudeStatus.teamReady);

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
