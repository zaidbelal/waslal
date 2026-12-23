import 'dart:async';
import 'package:firebase_core/firebase_core.dart';

/// Never expose raw Firebase messages, document paths or console URLs in the UI.
String readFailure(Object? error, String subject) {
  if (error is TimeoutException)
    return 'انتهت مهلة تحميل $subject. حاول مجددًا.';
  if (error is FormatException || error is TypeError) {
    return 'تعذرت قراءة بعض بيانات $subject. راجع الدعم الفني.';
  }
  if (error is FirebaseException) {
    switch (error.code) {
      case 'failed-precondition':
        return 'تعذر تحميل $subject. اطلب من الدعم التحقق من فهارس البيانات.';
      case 'permission-denied':
        return 'لا يملك حسابك صلاحية قراءة $subject. راجع الإدارة.';
      case 'unauthenticated':
        return 'انتهت جلسة الدخول. سجّل الدخول مجددًا.';
      case 'unavailable':
      case 'deadline-exceeded':
      case 'network-request-failed':
        return 'تعذر الاتصال لتحميل $subject. تحقق من الإنترنت ثم أعد المحاولة.';
      case 'resource-exhausted':
        return 'الخدمة مشغولة حاليًا. أعد المحاولة لاحقًا.';
    }
  }
  return 'تعذر تحميل $subject. أعد المحاولة.';
}
