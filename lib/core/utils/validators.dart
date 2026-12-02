import 'package:attendance/core/config/constants.dart';

/// Validation utilities for forms
class Validators {
  /// Validates email format
  static String? validateEmail(String? value) {
    if (value == null || value.isEmpty) {
      return 'Email is required';
    }

    final email = value.trim().toLowerCase();

    if (!ValidationPatterns.emailRegex.hasMatch(email)) {
      return 'Enter a valid email';
    }

    return null;
  }

  /// Validates password strength
  static String? validatePassword(String? value) {
    if (value == null || value.isEmpty) {
      return 'Password is required';
    }

    if (value.length < AppConstants.minPasswordLength) {
      return 'Password must be at least ${AppConstants.minPasswordLength} characters';
    }

    if (!ValidationPatterns.uppercaseRegex.hasMatch(value)) {
      return 'Password needs at least one uppercase letter (A-Z)';
    }

    if (!ValidationPatterns.lowercaseRegex.hasMatch(value)) {
      return 'Password needs at least one lowercase letter (a-z)';
    }

    if (!ValidationPatterns.digitRegex.hasMatch(value)) {
      return 'Password needs at least one number (0-9)';
    }

    return null;
  }

  /// Validates name
  static String? validateName(String? value) {
    if (value == null || value.isEmpty) {
      return 'Name is required';
    }

    if (value.length < 3) {
      return 'Name must be at least 3 characters';
    }

    return null;
  }

  /// Validates phone number. Optional (approved 2026-11-05): an empty
  /// value passes; a non-empty value must still look like a real number.
  static String? validatePhoneNumber(String? value) {
    if (value == null || value.isEmpty) {
      return null;
    }

    if (value.length < 11) {
      return 'Enter a valid phone number';
    }

    return null;
  }

  /// Title is optional (owner decision 2026-12-02): only a length cap.
  static String? validateTitle(String? value) {
    if (value != null && value.trim().length > 100) {
      return 'Title is too long';
    }
    return null;
  }

  /// Department is optional (owner decision 2026-12-02): only a length cap.
  static String? validateDepartment(String? value) {
    if (value != null && value.trim().length > 100) {
      return 'Department is too long';
    }
    return null;
  }

  /// Validates task title
  static String? validateTaskTitle(String? value) {
    if (value == null || value.isEmpty) {
      return 'Task title is required';
    }

    if (value.trim().length < 3) {
      return 'Task title must be at least 3 characters';
    }

    return null;
  }

  /// Validates post text
  static String? validatePostText(String? value) {
    if (value == null || value.trim().isEmpty) {
      return 'Post cannot be empty';
    }

    return null;
  }
}
