import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:file_picker/file_picker.dart';
import '../providers/theme_provider.dart';
import '../services/api_service.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  String _appVersion = '1.0.0';
  bool _testing = false;
  String? _lastTestResult;
  String _baseUrl = '';
  final TextEditingController _urlController = TextEditingController();
  ApiService? _api;
  String? _pdfSaveDir;

  @override
  void initState() {
    super.initState();
    _loadAppVersion();
    _loadApiService();
    _loadPdfDir();
  }

  Future<void> _loadApiService() async {
    final api = await ApiService.load();
    setState(() {
      _api = api;
      _baseUrl = api.baseUrl;
      _urlController.text = api.baseUrl;
    });
  }

  Future<void> _loadAppVersion() async {
    try {
      final packageInfo = await PackageInfo.fromPlatform();
      setState(() {
        _appVersion = packageInfo.version;
      });
    } catch (_) {}
  }

  Future<void> _saveBaseUrl() async {
    final newUrl = _urlController.text.trim();
    if (newUrl.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter a valid server URL')),
      );
      return;
    }

    await ApiService.saveBaseUrl(newUrl);
    final updatedApi = await ApiService.load();

    setState(() {
      _api = updatedApi;
      _baseUrl = newUrl;
    });

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Server URL updated successfully!')),
    );
  }

  Future<void> _loadPdfDir() async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      _pdfSaveDir = prefs.getString('pdf_save_dir');
    });
  }

  Future<void> _changePdfDir() async {
    final picked = await FilePicker.platform.getDirectoryPath(
      dialogTitle: 'Select default PDF folder',
      initialDirectory: _pdfSaveDir,
    );
    if (picked != null) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('pdf_save_dir', picked);
      if (!mounted) return;
      setState(() {
        _pdfSaveDir = picked;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Default PDF folder updated')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final themeProvider = Provider.of<ThemeProvider>(context);

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: _api == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              children: [
                // ====== Server URL section ======
                ListTile(
                  title: const Text('Server URL'),
                  subtitle: Text(_baseUrl),
                  leading: const Icon(Icons.link),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16.0),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _urlController,
                          decoration: const InputDecoration(
                            labelText: 'Enter new server URL',
                            hintText: 'e.g. http://10.0.2.2:8000',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      ElevatedButton(
                        onPressed: _saveBaseUrl,
                        child: const Text('Save'),
                      ),
                    ],
                  ),
                ),
                const Divider(),
              // ====== Default PDF folder ======
              ListTile(
                title: const Text('Default PDF folder'),
                subtitle: Text(_pdfSaveDir ?? 'Not set'),
                leading: const Icon(Icons.folder_outlined),
                trailing: TextButton(
                  onPressed: _changePdfDir,
                  child: const Text('Change'),
                ),
              ),
              const Divider(),

                // ====== Connectivity Test ======
                ListTile(
                  title: const Text('Server Connectivity'),
                  subtitle: Text(
                    _lastTestResult ??
                        'Test if the backend server is reachable and accepting uploads',
                  ),
                  leading: const Icon(Icons.network_check),
                  trailing: _testing
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : null,
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16.0),
                  child: Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _testing
                              ? null
                              : () async {
                                  setState(() {
                                    _testing = true;
                                    _lastTestResult = null;
                                  });
                                  final ok = await _api!.healthCheck();
                                  setState(() {
                                    _testing = false;
                                    _lastTestResult = ok
                                        ? 'Health OK (GET /)'
                                        : 'Health check failed';
                                  });
                                  if (!mounted) return;
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(content: Text(_lastTestResult!)),
                                  );
                                },
                          icon: const Icon(Icons.check_circle_outline),
                          label: const Text('Test Connection'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: _testing
                              ? null
                              : () async {
                                  setState(() {
                                    _testing = true;
                                    _lastTestResult = null;
                                  });
                                  try {
                                    final res = await _api!.testUpload();
                                    setState(() {
                                      _lastTestResult =
                                          'Upload OK: ${res['total_detections'] ?? 0} detections';
                                    });
                                  } catch (e) {
                                    setState(() {
                                      _lastTestResult = 'Upload failed: $e';
                                    });
                                  } finally {
                                    setState(() {
                                      _testing = false;
                                    });
                                  }
                                  if (!mounted) return;
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(content: Text(_lastTestResult!)),
                                  );
                                },
                          icon: const Icon(Icons.cloud_upload),
                          label: const Text('Test Upload'),
                        ),
                      ),
                    ],
                  ),
                ),
                const Divider(),

                // ====== Theme Toggle ======
                SwitchListTile(
                  title: const Text('Dark Mode'),
                  subtitle: const Text('Toggle between light and dark theme'),
                  value: themeProvider.isDarkMode,
                  onChanged: (_) => themeProvider.toggleTheme(),
                  secondary: Icon(
                    themeProvider.isDarkMode
                        ? Icons.dark_mode
                        : Icons.light_mode,
                  ),
                ),
                const Divider(),

                // ====== Privacy Policy ======
                ListTile(
                  title: const Text('Privacy Policy'),
                  subtitle: const Text('View our privacy policy'),
                  leading: const Icon(Icons.privacy_tip),
                  onTap: () {
                    showDialog(
                      context: context,
                      builder: (context) => AlertDialog(
                        title: const Text('Privacy Policy'),
                        content: const SingleChildScrollView(
                          child: Text(
                            'This is a placeholder for the Privacy Policy. '
                            'In a production app, this would contain detailed '
                            'information about how user data is collected, stored, '
                            'and used. The app stores scan results locally on your device '
                            'and may send images to a backend server for analysis.',
                          ),
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(context),
                            child: const Text('Close'),
                          ),
                        ],
                      ),
                    );
                  },
                ),

                // ====== Terms of Service ======
                ListTile(
                  title: const Text('Terms of Service'),
                  subtitle: const Text('View terms and conditions'),
                  leading: const Icon(Icons.description),
                  onTap: () {
                    showDialog(
                      context: context,
                      builder: (context) => AlertDialog(
                        title: const Text('Terms of Service'),
                        content: const SingleChildScrollView(
                          child: Text(
                            'This is a placeholder for the Terms of Service. '
                            'In a production app, this would contain detailed '
                            'terms and conditions for using the AutoScan application. '
                            'Users are responsible for ensuring they have permission '
                            'to scan and analyze the vehicles in question.',
                          ),
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(context),
                            child: const Text('Close'),
                          ),
                        ],
                      ),
                    );
                  },
                ),
                const Divider(),

                // ====== App Version ======
                ListTile(
                  title: const Text('App Version'),
                  subtitle: Text('Version $_appVersion'),
                  leading: const Icon(Icons.info),
                ),
              ],
            ),
    );
  }
}
