import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import '../firebase_bootstrap.dart';
import '../models/account_user.dart';

class AccountAuthException implements Exception {
  const AccountAuthException(this.message);

  final String message;

  @override
  String toString() => message;
}

class AccountRepository {
  const AccountRepository();

  /// On a network that blocks Google, the Firebase scripts never load and never
  /// report an error. After this time the user continues as a guest, and is
  /// signed in if the scripts do arrive later.
  static const _guestFallbackDelay = Duration(seconds: 5);

  bool get isConfigured => FirebaseBootstrap.isConfigured;

  /// Loads Firebase on first listen, so that the app can draw its first frame
  /// without waiting for the Firebase scripts.
  Stream<AccountUser?> authStateChanges() async* {
    if (!isConfigured) {
      yield null;
      return;
    }
    final initialization = FirebaseBootstrap.ensureInitialized();
    final isSlow = await Future.any([
      initialization.then((_) => false),
      Future.delayed(_guestFallbackDelay, () => true),
    ]);
    if (isSlow) {
      yield null;
    }
    await initialization;
    yield* FirebaseAuth.instance.authStateChanges().map((user) {
      return user == null ? null : AccountUser.fromFirebase(user);
    });
  }

  Future<void> signInWithGoogle() async {
    if (!isConfigured) {
      throw const AccountAuthException('Googleログインはまだ設定されていません。');
    }
    await FirebaseBootstrap.ensureInitialized();

    final provider = GoogleAuthProvider()
      ..setCustomParameters({'prompt': 'select_account'});

    if (kIsWeb) {
      await FirebaseAuth.instance.signInWithPopup(provider);
      return;
    }

    await FirebaseAuth.instance.signInWithProvider(provider);
  }

  Future<void> signOut() async {
    if (!isConfigured) {
      return;
    }
    await FirebaseBootstrap.ensureInitialized();
    await FirebaseAuth.instance.signOut();
  }

  Future<String> getIdToken({bool forceRefresh = false}) async {
    if (!isConfigured) {
      throw const AccountAuthException('Googleログインはまだ設定されていません。');
    }
    await FirebaseBootstrap.ensureInitialized();
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      throw const AccountAuthException('アカウント連携が必要です。');
    }
    final token = await user.getIdToken(forceRefresh);
    if (token == null || token.isEmpty) {
      throw const AccountAuthException('認証情報を取得できませんでした。');
    }
    return token;
  }
}
