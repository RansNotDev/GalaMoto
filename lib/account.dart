import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:local_auth/local_auth.dart';

import 'garage.dart';

class Account {
  Future<void>? _setup;
  Future<void> _initialize() async {
    await Firebase.initializeApp();
    await GoogleSignIn.instance.initialize();
  }

  Future<void> initialize() => _setup ??= _initialize();
  String identity(User user) => user.providerData
      .firstWhere((provider) => provider.providerId == 'google.com')
      .uid!;
  Future<OAuthCredential> credential() async {
    final account = await GoogleSignIn.instance.authenticate();
    return GoogleAuthProvider.credential(
      idToken: account.authentication.idToken,
    );
  }

  Future<Garage?> open({bool interactive = false}) async {
    await initialize();
    final auth = FirebaseAuth.instance;
    final user = interactive
        ? (await auth.signInWithCredential(await credential())).user
        : auth.currentUser;
    if (user == null) return null;
    final garage = await Garage.open(identity(user));
    if (garage.settings['lock'] == true && !await unlock()) return null;
    return garage;
  }

  Future<bool> unlock() => LocalAuthentication().authenticate(
    localizedReason: 'Unlock your private GalaMoto garage',
  );
  Future<void> signOut() async {
    await FirebaseAuth.instance.signOut();
    await GoogleSignIn.instance.signOut();
  }

  Future<void> delete(Garage garage) async {
    final user = FirebaseAuth.instance.currentUser!;
    await user.reauthenticateWithCredential(await credential());
    await user.delete();
    await garage.erase();
    await GoogleSignIn.instance.signOut();
  }
}
