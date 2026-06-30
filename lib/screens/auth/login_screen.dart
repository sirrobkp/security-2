import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:flutter_svg/flutter_svg.dart';
import '../../providers/auth_provider.dart';
import 'signup_screen.dart';
import 'forgot_password_screen.dart';
import '../../widgets/auth/auth_gradient_button.dart';
import '../../widgets/auth/auth_text_field.dart';


class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _obscurePassword = true;

  @override
  void initState() {
    super.initState();
    // Clear any previous error messages when screen loads
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Provider.of<AuthProvider>(context, listen: false).clearError();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<AuthProvider>(
      builder: (context, authProvider, child) {
        return Scaffold(
          body: Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color(0xFF0a0e1a),
                  Color(0xFF111827),
                  Color(0xFF1e3a8a),
                ],
              ),
            ),
            child: SafeArea(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  return SingleChildScrollView(
                    padding: const EdgeInsets.all(24),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        minHeight: constraints.maxHeight,
                      ),
                      child: IntrinsicHeight(
                        child: Form(
                          key: _formKey,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const SizedBox(height: 40),
                              
                              // Logo and Title
                              Center(
                                child: Column(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.all(12),
                                      decoration: BoxDecoration(
                                        gradient: LinearGradient(
                                          colors: [Color(0xFF3b82f6), Color(0xFF0a0e1a).withOpacity(0.8)],
                                        ),
                                        borderRadius: BorderRadius.circular(30),
                                        boxShadow: [
                                          BoxShadow(
                                            color: const Color(0xFF3b82f6).withOpacity(0.3),
                                            blurRadius: 20,
                                            offset: const Offset(0, 10),
                                          ),
                                        ],
                                      ),
                                      child: SvgPicture.asset(
                                        'assets/icons/logo.svg',
                                        width: 48,
                                        height: 48,
                                        color: Colors.white,
                                        placeholderBuilder: (BuildContext context) => Container(
                                          width: 48,
                                          height: 48,
                                          child: const Icon(
                                            Icons.security,
                                            color: Colors.white,
                                            size: 32,
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 24),
                                    const Text(
                                      'Welcome Back',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 28,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    Text(
                                      'Sign in to continue',
                                      style: TextStyle(
                                        color: Colors.white.withOpacity(0.6),
                                        fontSize: 16,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 48),

                              // Error Message with more descriptive text
                              if (authProvider.errorMessage != null) ...[
                                Container(
                                  padding: const EdgeInsets.all(16),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFef4444).withOpacity(0.1),
                                    borderRadius: BorderRadius.circular(16),
                                    border: Border.all(
                                      color: const Color(0xFFef4444).withOpacity(0.3),
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      const Icon(
                                        Icons.error_outline,
                                        color: Color(0xFFf87171),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            const Text(
                                              'Authentication Error',
                                              style: TextStyle(
                                                color: Color(0xFFf87171),
                                                fontSize: 14,
                                                fontWeight: FontWeight.bold,
                                              ),
                                            ),
                                            const SizedBox(height: 4),
                                            Text(
                                              authProvider.errorMessage!,
                                              style: const TextStyle(
                                                color: Color(0xFFf87171),
                                                fontSize: 13,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 20),
                              ],

                              // Email Field
                              AuthTextField(
                                controller: _emailController,
                                label: 'Email',
                                icon: Icons.email_outlined,
                                validator: (value) {
                                  if (value == null || value.isEmpty) {
                                    return 'Please enter your email';
                                  }
                                  if (!value.contains('@') || !value.contains('.')) {
                                    return 'Invalid email format';
                                  }
                                  return null;
                                },
                              ),
                              const SizedBox(height: 16),

                              // Password Field
                              AuthTextField(
                                controller: _passwordController,
                                label: 'Password',
                                icon: Icons.lock_outline,
                                obscureText: _obscurePassword,
                                suffixIcon: IconButton(
                                  icon: Icon(
                                    _obscurePassword
                                        ? Icons.visibility_off
                                        : Icons.visibility,
                                    color: Colors.white.withOpacity(0.5),
                                  ),
                                  onPressed: () {
                                    setState(() {
                                      _obscurePassword = !_obscurePassword;
                                    });
                                  },
                                ),
                                validator: (value) {
                                  if (value == null || value.isEmpty) {
                                    return 'Please enter your password';
                                  }
                                  if (value.length < 6) {
                                    return 'Password must be at least 6 characters';
                                  }
                                  return null;
                                },
                              ),
                              const SizedBox(height: 12),

                              // Forgot Password
                              Align(
                                alignment: Alignment.centerRight,
                                child: TextButton(
                                  onPressed: () {
                                    Navigator.push(
                                      context,
                                      MaterialPageRoute(
                                        builder: (context) => const ForgotPasswordScreen(),
                                      ),
                                    );
                                  },
                                  style: TextButton.styleFrom(
                                    foregroundColor: const Color(0xFF60a5fa),
                                  ),
                                  child: const Text('Forgot Password?'),
                                ),
                              ),
                              const SizedBox(height: 24),

                              // Login Button
                              AuthGradientButton(
                                text: 'Sign In',
                                isLoading: authProvider.isLoading,
                                onPressed: () async {
                                  if (_formKey.currentState!.validate() && !authProvider.isLoading) {
                                    final success = await authProvider.signIn(
                                      email: _emailController.text.trim(),
                                      password: _passwordController.text.trim(),
                                    );
                                    
                                    if (success && mounted) {
                                      // DON'T navigate manually - AuthWrapper will handle it
                                      print('✅ Login successful, AuthWrapper will show home');
                                    }
                                  }
                                },
                              ),
                              const SizedBox(height: 24),

                              // Sign Up Link
                              Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Text(
                                    "Don't have an account? ",
                                    style: TextStyle(
                                      color: Colors.white.withOpacity(0.6),
                                      fontSize: 14,
                                    ),
                                  ),
                                  GestureDetector(
                                    onTap: () {
                                      Navigator.push(
                                        context,
                                        MaterialPageRoute(
                                          builder: (context) => const SignUpScreen(),
                                        ),
                                      );
                                    },
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 12,
                                        vertical: 6,
                                      ),
                                      decoration: BoxDecoration(
                                        gradient: const LinearGradient(
                                          colors: [Color(0xFF3b82f6), Color(0xFF2563eb)],
                                        ),
                                        borderRadius: BorderRadius.circular(20),
                                      ),
                                      child: const Text(
                                        'Sign Up',
                                        style: TextStyle(
                                          color: Colors.white,
                                          fontSize: 14,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              // Add this temporary button in your login screen
                              // ElevatedButton(
                              //   onPressed: () async {
                              //     try {
                              //       // Test Firestore write
                              //       await FirebaseFirestore.instance
                              //           .collection('test')
                              //           .doc('connection_test')
                              //           .set({'timestamp': DateTime.now().toString()});
                              //       print('✅ Firestore write successful');

                              //       // Test Firestore read
                              //       final doc = await FirebaseFirestore.instance
                              //           .collection('test')
                              //           .doc('connection_test')
                              //           .get();
                              //       print('✅ Firestore read successful: ${doc.data()}');

                              //       ScaffoldMessenger.of(context).showSnackBar(
                              //         const SnackBar(
                              //           content: Text('Firestore connection successful!'),
                              //           backgroundColor: Color(0xFF22c55e),
                              //         ),
                              //       );
                              //     } catch (e) {
                              //       print('❌ Firestore test failed: $e');
                              //       ScaffoldMessenger.of(context).showSnackBar(
                              //         SnackBar(
                              //           content: Text('Firestore error: $e'),
                              //           backgroundColor: Color(0xFFef4444),
                              //         ),
                              //       );
                              //     }
                              //   },
                              //   child: Text('Test Firestore'),
                              // ),
                              
                              // const SizedBox(height: 20),
                              
                              // // Demo Credentials
                              // Container(
                              //   padding: const EdgeInsets.all(16),
                              //   decoration: BoxDecoration(
                              //     color: Colors.white.withOpacity(0.05),
                              //     borderRadius: BorderRadius.circular(16),
                              //     border: Border.all(
                              //       color: Colors.white.withOpacity(0.1),
                              //     ),
                              //   ),
                              //   child: Column(
                              //     children: [
                              //       const Text(
                              //         'Demo Credentials',
                              //         style: TextStyle(
                              //           color: Colors.white70,
                              //           fontSize: 12,
                              //           fontWeight: FontWeight.w600,
                              //         ),
                              //       ),
                              //       const SizedBox(height: 8),
                              //       Text(
                              //         'Email: test@example.com',
                              //         style: TextStyle(
                              //           color: Colors.white.withOpacity(0.5),
                              //           fontSize: 11,
                              //         ),
                              //       ),
                              //       Text(
                              //         'Password: password123',
                              //         style: TextStyle(
                              //           color: Colors.white.withOpacity(0.5),
                              //           fontSize: 11,
                              //         ),
                              //       ),
                              //     ],
                              //   ),
                              // ),
                              
                              // Extra bottom padding to ensure no dark space
                              const SizedBox(height: 32),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }
}