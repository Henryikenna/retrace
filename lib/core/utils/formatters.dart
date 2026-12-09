/// "45 m", "980 m", "1.2 km".
String formatDistance(double meters) {
  final rounded = meters.isFinite ? meters.round() : 0;
  if (rounded < 1000) return '$rounded m';
  return '${(meters / 1000).toStringAsFixed(1)} km';
}

/// "0:45", "12:05", "1:02:05".
String formatDuration(Duration duration) {
  final total = duration.isNegative ? 0 : duration.inSeconds;
  final hours = total ~/ 3600;
  final minutes = (total % 3600) ~/ 60;
  final seconds = total % 60;
  final ss = seconds.toString().padLeft(2, '0');
  if (hours == 0) return '$minutes:$ss';
  return '$hours:${minutes.toString().padLeft(2, '0')}:$ss';
}

const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

/// "Tue 9 Dec", or "Tue 9 Dec 2025" when [date] isn't in [now]'s year.
String formatDay(DateTime date, {required DateTime now}) {
  final day =
      '${_weekdays[date.weekday - 1]} ${date.day} ${_months[date.month - 1]}';
  return date.year == now.year ? day : '$day ${date.year}';
}

const _compassPoints = ['N', 'NE', 'E', 'SE', 'S', 'SW', 'W', 'NW'];

/// The nearest of the eight compass points for [bearingDegrees].
String compassDirection(double bearingDegrees) {
  final normalised = bearingDegrees % 360;
  return _compassPoints[(normalised / 45).round() % 8];
}
