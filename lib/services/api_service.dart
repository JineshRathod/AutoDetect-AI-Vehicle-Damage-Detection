import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

class ApiService {
  // Default local dev server
  static const String _defaultUrl = 'http://10.105.17.108:8000';
  static const String _prefsKey = 'api_base_url';

  late String baseUrl;

  ApiService({String? customUrl}) {
    baseUrl = customUrl ?? _defaultUrl;
  }

  /// Load saved base URL from SharedPreferences
  static Future<ApiService> load() async {
    final prefs = await SharedPreferences.getInstance();
    final savedUrl = prefs.getString(_prefsKey) ?? _defaultUrl;
    return ApiService(customUrl: savedUrl);
  }

  /// Save new base URL to SharedPreferences
  static Future<void> saveBaseUrl(String url) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefsKey, url);
  }

  /// Get proper URI for backend (handles Android emulator localhost fix)
  Uri _detectUri() {
    try {
      final uri = Uri.parse('$baseUrl/detect/');
      if (Platform.isAndroid &&
          (uri.host == 'localhost' || uri.host == '127.0.0.1')) {
        // Redirect localhost to Android emulator loopback
        return uri.replace(host: '10.0.2.2');
      }
      return uri;
    } catch (_) {
      return Uri.parse('$baseUrl/detect/');
    }
  }

  // ==========================================================================
  // 🧠 Analyze multiple images with selected damage classes
  // ==========================================================================
  Future<List<Map<String, dynamic>>> analyzeImages({
    required List<File> imageFiles,
    required List<String> selectedClasses,
  }) async {
    final uri = _detectUri();
    print('📤 Sending request to: $uri');

    List<Map<String, dynamic>> results = [];

    try {
      for (final imageFile in imageFiles) {
        print('➡️ Uploading image: ${imageFile.path}');
        final request = http.MultipartRequest('POST', uri);

        // Attach the file
        request.files.add(
          await http.MultipartFile.fromPath('file', imageFile.path),
        );

        // Add selected damage classes
        request.fields['classes'] = selectedClasses.join(',');

        // Send the request with extended timeout
        final streamedResponse = await request.send().timeout(
          const Duration(seconds: 90),
          onTimeout: () {
            throw TimeoutException('Upload timed out (over 90s).');
          },
        );

        final response = await http.Response.fromStream(streamedResponse);

        print('✅ Response [${response.statusCode}] for ${imageFile.path}');

        if (response.statusCode == 200) {
          final jsonResponse =
              json.decode(response.body) as Map<String, dynamic>;
          jsonResponse['image_path'] = imageFile.path;
          results.add(jsonResponse);
        } else {
          print('❌ Error ${response.statusCode}: ${response.body}');
          throw HttpException(
            'Failed to analyze image (${response.statusCode}): ${response.body}',
          );
        }
      }

      return results;
    } on SocketException catch (e) {
      print('❌ SocketException: $e');
      throw Exception(
        'Network error. Ensure the device and server are on the same Wi-Fi: $e',
      );
    } on TimeoutException catch (e) {
      print('⏱️ TimeoutException: $e');
      throw Exception(
        'Request timed out. Check your server speed or connectivity.',
      );
    } on HttpException catch (e) {
      print('❌ HttpException: $e');
      throw Exception('Server responded with error: $e');
    } on FormatException catch (e) {
      print('⚠️ FormatException: $e');
      throw Exception('Invalid response format. Server may have crashed.');
    } catch (e) {
      print('🔥 Unknown Error: $e');
      throw Exception('Unexpected error during image analysis: $e');
    }
  }

  // ==========================================================================
  // 🌐 Health check (GET /)
  // ==========================================================================
  Future<bool> healthCheck() async {
    try {
      var uri = Uri.parse(baseUrl);
      if (Platform.isAndroid &&
          (uri.host == 'localhost' || uri.host == '127.0.0.1')) {
        uri = uri.replace(host: '10.0.2.2');
      }

      print('🩺 Health check to: $uri');
      final resp = await http.get(uri).timeout(const Duration(seconds: 10));

      print('✅ Health check status: ${resp.statusCode}');
      return resp.statusCode == 200;
    } catch (e) {
      print('❌ Health check failed: $e');
      return false;
    }
  }

  // ==========================================================================
  // 🧪 Test upload with 1x1 transparent PNG (pipeline check)
  // ==========================================================================
  Future<Map<String, dynamic>> testUpload() async {
    final tmpDir = Directory.systemTemp;
    final testFile = File('${tmpDir.path}/autoscan_test.png');

    // 1x1 transparent pixel PNG
    final bytes = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR4nGNgYAAAAAMAASsJTYQAAAAASUVORK5CYII=',
    );
    await testFile.writeAsBytes(bytes, flush: true);

    final uri = _detectUri();
    print('🧪 Sending test upload to $uri');

    try {
      final request = http.MultipartRequest('POST', uri);
      request.files.add(
        await http.MultipartFile.fromPath('file', testFile.path),
      );

      final streamed = await request.send().timeout(
        const Duration(seconds: 30),
        onTimeout: () {
          throw TimeoutException('Test upload timed out.');
        },
      );

      final resp = await http.Response.fromStream(streamed);
      print('🧩 Test upload status: ${resp.statusCode}');

      if (resp.statusCode == 200) {
        return json.decode(resp.body) as Map<String, dynamic>;
      }

      throw Exception('Test upload failed: ${resp.statusCode} - ${resp.body}');
    } catch (e) {
      print('❌ Test upload error: $e');
      throw Exception('Test upload failed: $e');
    }
  }
}
