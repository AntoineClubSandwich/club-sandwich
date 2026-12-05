const _months = [
  'janvier',
  'février',
  'mars',
  'avril',
  'mai',
  'juin',
  'juillet',
  'août',
  'septembre',
  'octobre',
  'novembre',
  'décembre',
];
const _weekdays = [
  'Lundi',
  'Mardi',
  'Mercredi',
  'Jeudi',
  'Vendredi',
  'Samedi',
  'Dimanche',
];

String frenchMonth(DateTime date) => _months[date.month - 1];

String frenchWeekday(DateTime date) => _weekdays[date.weekday - 1];

String agendaDate(DateTime date) =>
    '${frenchWeekday(date)} ${date.day} ${frenchMonth(date)}';

String formatLongFrenchDate(DateTime date) =>
    '${date.day} ${frenchMonth(date)} ${date.year}';

String? meetingTime(String? cateringClosesAt) {
  if (cateringClosesAt == null) return null;
  final arrival = recommendedArrivalFromDatabase(cateringClosesAt);
  final time = arrival.replaceFirst(':', ' h ');
  return arrival.compareTo(formatDatabaseTime(cateringClosesAt)) > 0
      ? '$time la veille'
      : time;
}

String formatDatabaseTime(String value) {
  final parts = value.split(':');
  return parts.length >= 2 ? '${parts[0]}:${parts[1]}' : value;
}

String formatFrenchDateTime(DateTime value) {
  final localValue = value.toLocal();
  final hours = localValue.hour.toString().padLeft(2, '0');
  final minutes = localValue.minute.toString().padLeft(2, '0');
  return '${formatLongFrenchDate(localValue)}\n$hours:$minutes';
}

String recommendedArrivalFromDatabase(String cateringClosesAt) {
  final parts = cateringClosesAt.split(':');
  final hour = int.parse(parts[0]);
  final minute = int.parse(parts[1]);
  final totalMinutes = (hour * 60 + minute - 15) % (24 * 60);
  return '${(totalMinutes ~/ 60).toString().padLeft(2, '0')}:'
      '${(totalMinutes % 60).toString().padLeft(2, '0')}';
}

String? validateOptionalEmail(String? value) {
  final email = value?.trim() ?? '';
  if (email.isEmpty) return null;
  final separator = email.indexOf('@');
  final lastDot = email.lastIndexOf('.');
  if (separator <= 0 ||
      separator == email.length - 1 ||
      lastDot <= separator + 1 ||
      lastDot == email.length - 1) {
    return 'Saisissez une adresse e-mail valide.';
  }
  return null;
}
