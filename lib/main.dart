import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_sign_in/google_sign_in.dart';

import 'firebase_options.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Файл firebase_options.dart создаётся командой flutterfire configure.
  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );

  runApp(const MyApp());
}

final AuthService _authService = AuthService();

class AuthService {
  final FirebaseAuth _firebaseAuth = FirebaseAuth.instance;
  final GoogleSignIn _googleSignIn = GoogleSignIn.instance;
  bool _googleInitialized = false;

  Future<void> _initializeGoogleSignIn() async {
    if (_googleInitialized) return;

    await _googleSignIn.initialize();
    _googleInitialized = true;
  }

  Future<void> signInWithGoogle() async {
    if (kIsWeb) {
      // На Web Firebase сам открывает окно авторизации Google.
      await _firebaseAuth.signInWithPopup(GoogleAuthProvider());
      return;
    }

    if (!_googleSignIn.supportsAuthenticate()) {
      throw UnsupportedError(
        'Интерактивный вход Google не поддерживается на этой платформе.',
      );
    }

    await _initializeGoogleSignIn();

    // Получаем аккаунт Google и его ID-токен для Firebase.
    final GoogleSignInAccount account = await _googleSignIn.authenticate();
    final String? idToken = account.authentication.idToken;

    if (idToken == null) {
      throw StateError('Google не вернул ID-токен. Проверьте настройки OAuth.');
    }

    final OAuthCredential credential = GoogleAuthProvider.credential(
      idToken: idToken,
    );

    await _firebaseAuth.signInWithCredential(credential);
  }

  Future<void> signInWithGitHub() async {
    final OAuthProvider githubProvider = OAuthProvider('github.com')
      ..addScope('user:email');

    if (kIsWeb) {
      await _firebaseAuth.signInWithPopup(githubProvider);
    } else {
      // На Android и iOS Firebase открывает безопасную OAuth-страницу.
      await _firebaseAuth.signInWithProvider(githubProvider);
    }
  }

  Future<void> signOut() async {
    final bool usedGoogle = !kIsWeb &&
        (_firebaseAuth.currentUser?.providerData.any(
              (UserInfo info) => info.providerId == 'google.com',
            ) ??
            false);

    try {
      if (usedGoogle) {
        await _initializeGoogleSignIn();
        await _googleSignIn.signOut();
      }
    } finally {
      // Сессию Firebase завершаем даже при ошибке выхода из Google SDK.
      await _firebaseAuth.signOut();
    }
  }
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Flutter Demo',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.deepPurple),
        useMaterial3: true,
      ),
      home: const AuthGate(),
    );
  }
}

class AuthGate extends StatelessWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<User?>(
      // Поток автоматически переключает экран после входа и выхода.
      stream: FirebaseAuth.instance.authStateChanges(),
      builder: (BuildContext context, AsyncSnapshot<User?> snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }

        if (snapshot.hasError) {
          return Scaffold(
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  'Не удалось получить состояние авторизации: '
                  '${snapshot.error}',
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          );
        }

        final User? user = snapshot.data;
        if (user == null) return const LoginPage();

        return const MyHomePage(title: 'Flutter Demo Home Page');
      },
    );
  }
}

enum LoginMethod { google, github }

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  LoginMethod? _loadingMethod;
  String? _errorMessage;

  Future<void> _signIn(LoginMethod method) async {
    setState(() {
      _loadingMethod = method;
      _errorMessage = null;
    });

    try {
      if (method == LoginMethod.google) {
        await _authService.signInWithGoogle();
      } else {
        await _authService.signInWithGitHub();
      }
      // После успешного входа AuthGate сам откроет главную страницу.
    } on FirebaseAuthException catch (error) {
      if (mounted) {
        setState(() => _errorMessage = _firebaseErrorText(error));
      }
    } on GoogleSignInException catch (error) {
      if (!mounted) return;

      // Закрытие окна входа пользователем не считаем ошибкой.
      if (error.code != GoogleSignInExceptionCode.canceled) {
        setState(() {
          _errorMessage = 'Ошибка входа Google: '
              '${error.description ?? error.code.name}';
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() => _errorMessage = 'Ошибка входа: $error');
      }
    } finally {
      if (mounted) setState(() => _loadingMethod = null);
    }
  }

  String _firebaseErrorText(FirebaseAuthException error) {
    switch (error.code) {
      case 'account-exists-with-different-credential':
        return 'Этот email уже используется с другим способом входа. '
            'Сначала войдите ранее выбранным способом.';
      case 'operation-not-allowed':
        return 'Этот провайдер не включён в консоли Firebase.';
      case 'user-disabled':
        return 'Этот аккаунт заблокирован.';
      case 'network-request-failed':
        return 'Нет соединения с сетью. Проверьте подключение.';
      case 'unauthorized-domain':
        return 'Домен приложения не добавлен в Authorised domains Firebase.';
      case 'popup-closed-by-user':
      case 'cancelled-popup-request':
      case 'web-context-cancelled':
        return 'Окно авторизации было закрыто.';
      default:
        return 'Ошибка Firebase: ${error.message ?? error.code}';
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool isLoading = _loadingMethod != null;

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Icon(
                    Icons.lock_outline,
                    size: 72,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  const SizedBox(height: 20),
                  Text(
                    'Вход в приложение',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Выберите способ авторизации',
                    textAlign: TextAlign.center,
                  ),
                  if (_errorMessage != null) ...<Widget>[
                    const SizedBox(height: 24),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.errorContainer,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        _errorMessage!,
                        style: TextStyle(
                          color:
                              Theme.of(context).colorScheme.onErrorContainer,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 32),
                  FilledButton.icon(
                    onPressed: isLoading
                        ? null
                        : () => _signIn(LoginMethod.google),
                    icon: _loadingMethod == LoginMethod.google
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.g_mobiledata, size: 32),
                    label: const Text('Войти через Google'),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(52),
                    ),
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: isLoading
                        ? null
                        : () => _signIn(LoginMethod.github),
                    icon: _loadingMethod == LoginMethod.github
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.code),
                    label: const Text('Войти через GitHub'),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(52),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class MyHomePage extends StatefulWidget {
  const MyHomePage({super.key, required this.title});

  final String title;

  @override
  State<MyHomePage> createState() => _MyHomePageState();
}

class _MyHomePageState extends State<MyHomePage> {
  int _counter = 0;

  void _incrementCounter() {
    setState(() => _counter++);
  }

  Future<void> _signOut() async {
    try {
      await _authService.signOut();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Не удалось выйти: $error')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final User? user = FirebaseAuth.instance.currentUser;
    final String accountName = user?.displayName?.isNotEmpty == true
        ? user!.displayName!
        : user?.email ?? 'Пользователь';

    return Scaffold(
      appBar: AppBar(
        backgroundColor: Theme.of(context).colorScheme.inversePrimary,
        title: Text(widget.title),
        actions: <Widget>[
          IconButton(
            onPressed: _signOut,
            tooltip: 'Выйти из аккаунта',
            icon: const Icon(Icons.logout),
          ),
        ],
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              if (user?.photoURL != null) ...<Widget>[
                CircleAvatar(
                  radius: 40,
                  backgroundImage: NetworkImage(user!.photoURL!),
                ),
                const SizedBox(height: 16),
              ],
              Text(
                'Вы вошли как $accountName',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              if (user?.email != null) ...<Widget>[
                const SizedBox(height: 4),
                Text(user!.email!),
              ],
              const SizedBox(height: 20),
              FilledButton.icon(
                onPressed: () {
                  // Navigator добавляет экран профиля поверх текущего экрана.
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (BuildContext context) => const ProfilePage(),
                    ),
                  );
                },
                icon: const Icon(Icons.person),
                label: const Text('Открыть профиль'),
              ),
              const SizedBox(height: 32),
              const Text('Вы нажали на кнопку столько раз:'),
              Text(
                '$_counter',
                style: Theme.of(context).textTheme.headlineMedium,
              ),
            ],
          ),
        ),
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: _incrementCounter,
        tooltip: 'Увеличить',
        child: const Icon(Icons.add),
      ),
    );
  }
}

class ProfilePage extends StatefulWidget {
  const ProfilePage({super.key});

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  late Future<User?> _profileFuture;

  @override
  void initState() {
    super.initState();
    _profileFuture = _loadProfile();
  }

  Future<User?> _loadProfile() async {
    final User? user = FirebaseAuth.instance.currentUser;
    if (user == null) return null;

    // Обновляем данные пользователя с сервера Firebase.
    await user.reload();
    return FirebaseAuth.instance.currentUser;
  }

  void _refreshProfile() {
    setState(() {
      _profileFuture = _loadProfile();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Профиль'),
        // Кнопка назад автоматически вызывает Navigator.pop().
        actions: <Widget>[
          IconButton(
            onPressed: _refreshProfile,
            tooltip: 'Обновить профиль',
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: FutureBuilder<User?>(
        future: _profileFuture,
        builder: (BuildContext context, AsyncSnapshot<User?> snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }

          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      'Не удалось загрузить профиль: ${snapshot.error}',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      onPressed: _refreshProfile,
                      icon: const Icon(Icons.refresh),
                      label: const Text('Повторить'),
                    ),
                  ],
                ),
              ),
            );
          }

          final User? user = snapshot.data;
          if (user == null) {
            return const Center(child: Text('Пользователь не авторизован.'));
          }

          final String providers = user.providerData
              .map((UserInfo info) => info.providerId)
              .join(', ');

          return ListView(
            padding: const EdgeInsets.all(24),
            children: <Widget>[
              Center(
                child: CircleAvatar(
                  radius: 48,
                  backgroundImage: user.photoURL == null
                      ? null
                      : NetworkImage(user.photoURL!),
                  child: user.photoURL == null
                      ? const Icon(Icons.person, size: 48)
                      : null,
                ),
              ),
              const SizedBox(height: 24),
              Text(
                user.displayName?.isNotEmpty == true
                    ? user.displayName!
                    : 'Без имени',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 8),
              Text(
                user.email ?? 'Email не указан',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 32),
              const Text(
                'UID пользователя',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 4),
              SelectableText(user.uid),
              const SizedBox(height: 20),
              const Text(
                'Способы входа',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 4),
              Text(providers.isEmpty ? 'Не указаны' : providers),
              const SizedBox(height: 32),
              OutlinedButton.icon(
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(Icons.arrow_back),
                label: const Text('Вернуться на главную'),
              ),
            ],
          );
        },
      ),
    );
  }
}