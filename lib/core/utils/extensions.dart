import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:intl/intl.dart';

/// DateTime extensions
extension DateTimeExt on DateTime {
  /// Formats DateTime to readable string
  String toReadableString() {
    return DateFormat('MMM dd, yyyy - hh:mm a').format(this);
  }

  /// Formats DateTime to short date string
  String toShortDate() {
    return DateFormat('MMM dd, yyyy').format(this);
  }

  /// Formats DateTime to time only
  String toTimeOnly() {
    return DateFormat('hh:mm a').format(this);
  }

  /// Returns true if date is today
  bool get isToday {
    final now = DateTime.now();
    return year == now.year && month == now.month && day == now.day;
  }

  /// Returns true if date is yesterday
  bool get isYesterday {
    final yesterday = DateTime.now().subtract(const Duration(days: 1));
    return year == yesterday.year &&
        month == yesterday.month &&
        day == yesterday.day;
  }
}

/// Timestamp extensions
extension TimestampExt on Timestamp {
  /// Converts Timestamp to DateTime
  DateTime toDateTime() => toDate();

  /// Formats Timestamp to readable string
  String toReadableString() => toDate().toReadableString();

  /// Formats Timestamp to short date string
  String toShortDate() => toDate().toShortDate();

  /// Formats Timestamp to time only
  String toTimeOnly() => toDate().toTimeOnly();

  /// Returns true if timestamp is today
  bool get isToday => toDate().isToday;

  /// Returns true if timestamp is yesterday
  bool get isYesterday => toDate().isYesterday;
}

/// String extensions
extension StringExt on String {
  /// Capitalizes first character
  String capitalize() {
    if (isEmpty) return this;
    return '${this[0].toUpperCase()}${substring(1)}';
  }

  /// Returns initials from name
  String getInitials() {
    if (isEmpty) return '';
    final parts = split(' ');
    return parts.map((e) => e.isNotEmpty ? e[0] : '').join().toUpperCase();
  }
}

/// List extensions
extension ListExt<T> on List<T> {
  /// Returns true if list is empty
  bool get isEmpty => length == 0;

  /// Returns true if list has items
  bool get isNotEmpty => length > 0;
}
