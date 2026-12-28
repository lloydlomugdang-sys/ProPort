String? personalNameError(String value, [String label = 'name']) {
  final name = value.trim();
  if (RegExp(r'\p{N}', unicode: true).hasMatch(name)) {
    return 'Names cannot contain numbers.';
  }
  if (name.isEmpty) return 'Please enter your $label.';
  if (name.length < 2 || name.length > 100) {
    return '$label must contain 2-100 characters.';
  }
  if (!RegExp(r"^[\p{L}\p{M} '\u2019-]+$", unicode: true).hasMatch(name) ||
      !RegExp(r'\p{L}', unicode: true).hasMatch(name)) {
    return 'Use letters, spaces, hyphens, or apostrophes for names.';
  }
  return null;
}

String? newPasswordError(String password) {
  if (password.isEmpty) return 'Please enter your new password.';
  if (password.length < 8 ||
      password.length > 128 ||
      !RegExp(r'[A-Z]').hasMatch(password) ||
      !RegExp(r'[a-z]').hasMatch(password) ||
      !RegExp(r'[0-9]').hasMatch(password)) {
    return 'Password must be 8-128 characters and include an uppercase letter, a lowercase letter, and a number.';
  }
  return null;
}

final _anyDigit = RegExp(r'\p{N}', unicode: true);
final _anyLetter = RegExp(r'\p{L}', unicode: true);

/// A person's name on the portfolio title page, such as "Dela Cruz, Juan A."
/// or "Prof. Maria Santos".
String? titlePageNameError(String value, String label) {
  final name = value.trim();
  if (_anyDigit.hasMatch(name)) return '$label cannot contain numbers.';
  if (!RegExp(r"^[\p{L}\p{M} .,'’-]+$", unicode: true).hasMatch(name) ||
      _anyLetter.allMatches(name).length < 2) {
    return '$label can only use letters, spaces, commas, periods, hyphens and apostrophes.';
  }
  return null;
}

/// Year and section, such as "4BSIT-1", "BSIT 4-A" or "3-1".
String? yearAndSectionError(String value) {
  final text = value.trim();
  if (!RegExp(r'^[\p{L}\p{N} ./()-]+$', unicode: true).hasMatch(text)) {
    return 'Year & Section can only use letters, numbers, spaces, hyphens, periods and slashes.';
  }
  if (!_anyLetter.hasMatch(text) &&
      !RegExp(r'\d\s*[-/.]\s*\d').hasMatch(text)) {
    return 'Enter your year and section, e.g. 4BSIT-1.';
  }
  return null;
}

/// Course (subject) name, such as "Free Elective" or "Intro to Computing 2".
String? courseNameError(String value) {
  final text = value.trim();
  if (_anyLetter.allMatches(text).length < 2) {
    return 'Enter the course name, e.g. Free Elective.';
  }
  if (!RegExp(
    r"^[\p{L}\p{M}\p{N} .,:;'’&()/+#-]+$",
    unicode: true,
  ).hasMatch(text)) {
    return 'Course can only use letters, numbers, spaces and common punctuation.';
  }
  return null;
}

/// Course code, such as "CCSFE4-18" or "IT 101".
String? courseCodeError(String value) {
  final text = value.trim();
  if (!RegExp(r'^[A-Za-z0-9 ./-]+$').hasMatch(text) ||
      !RegExp(r'[A-Za-z]').hasMatch(text) ||
      !RegExp(r'[0-9]').hasMatch(text)) {
    return 'Enter a course code with letters and numbers, e.g. CCSFE4-18.';
  }
  return null;
}

/// Optional wording the student types for the generated portfolio, such as a
/// section label, a creative title or a title-page heading. Blank is allowed
/// (the default wording is used), but text that is only numbers or symbols
/// is not.
String? displayTextError(String value, String label) {
  final text = value.trim();
  if (text.isEmpty) return null;
  if (!_anyLetter.hasMatch(text)) {
    return '$label needs words, not only numbers or symbols.';
  }
  return null;
}

/// A course or assessment in the Assessment List, such as "Quiz on SCAMPER".
/// Blank lines are handled by the screen. The server rejects < and >.
String? listedTextError(String value, String label) {
  if (RegExp('[<>]').hasMatch(value)) return '$label cannot use < or >.';
  return displayTextError(value, label);
}

/// A document title on Add a File, such as "Cybersecurity Seminar 2026".
String? documentTitleError(String value) {
  final text = value.trim();
  if (text.isEmpty) return 'Title is required.';
  if (text.length > 200) return 'Title cannot exceed 200 characters.';
  if (!_anyLetter.hasMatch(text)) {
    return 'Title needs words, not only numbers or symbols.';
  }
  return null;
}
