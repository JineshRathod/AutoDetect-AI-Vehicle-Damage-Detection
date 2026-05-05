import 'dart:convert';
import 'dart:io';
import 'package:damageapp/pages/results_page.dart';
import 'package:flutter/material.dart';
import '../models/scan_result.dart';
import '../services/database_helper.dart';
import 'scan_page.dart';
import 'history_page.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final DatabaseHelper _dbHelper = DatabaseHelper.instance;
  List<ScanResult> _recentScans = [];
  int _currentQuoteIndex = 0;

  final List<String> _quotes = [
    'Total Scans: ',
    'Damage Detected: ',
    'Average Severity: ',
  ];

  @override
  void initState() {
    super.initState();
    _loadRecentScans();
    _startQuoteRotation();
  }

  Future<void> _loadRecentScans() async {
    final scans = await _dbHelper.getAllScans();
    setState(() {
      _recentScans = scans.take(3).toList();
    });
  }

  void _startQuoteRotation() {
    Future.delayed(const Duration(seconds: 5), () {
      if (mounted) {
        setState(() {
          _currentQuoteIndex = (_currentQuoteIndex + 1) % _quotes.length;
        });
        _startQuoteRotation();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('AutoScan'),
        centerTitle: true,
        actions: [
          IconButton(
            icon: const Icon(Icons.settings),
            onPressed: () {
              Navigator.of(context).pushNamed('/settings');
            },
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _loadRecentScans,
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Rotating quotes/analytics card
              Card(
                elevation: 4,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Container(
                  padding: const EdgeInsets.all(24),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    gradient: LinearGradient(
                      colors: [
                        Theme.of(context).primaryColor,
                        Theme.of(context).primaryColor.withOpacity(0.7),
                      ],
                    ),
                  ),
                  child: Column(
                    children: [
                      Text(
                        _quotes[_currentQuoteIndex],
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        _recentScans.length.toString(),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 32,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 24),
              // Recent Scans Section
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Recent Scans',
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  TextButton(
                    onPressed: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (context) => const HistoryPage(),
                        ),
                      );
                    },
                    child: const Text('View All'),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              if (_recentScans.isEmpty)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(32.0),
                    child: Column(
                      children: [
                        Icon(
                          Icons.history,
                          size: 64,
                          color: Colors.grey.shade400,
                        ),
                        const SizedBox(height: 16),
                        Text(
                          'No scans yet',
                          style: TextStyle(
                            color: Colors.grey.shade600,
                            fontSize: 16,
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              else
                ..._recentScans.map((scan) => _buildScanCard(scan)),
              const SizedBox(height: 24),
              // Action Buttons
              ElevatedButton.icon(
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(builder: (context) => const ScanPage()),
                  );
                },
                icon: const Icon(Icons.camera_alt),
                label: const Text('Scan Now'),
                style: ElevatedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (context) => const HistoryPage(),
                    ),
                  );
                },
                icon: const Icon(Icons.history),
                label: const Text('View History'),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildScanCard(ScanResult scan) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: ListTile(
        leading:
            scan.processedImageBase64 != null &&
                scan.processedImageBase64!.isNotEmpty
            ? ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: _buildImageFromBase64(scan.processedImageBase64!),
              )
            : const Icon(Icons.image, size: 60),
        title: Text(scan.model),
        subtitle: Text('${scan.company} • ${scan.damageCount} damages'),
        trailing: Text(
          scan.createdAt.split('T')[0],
          style: TextStyle(color: Colors.grey.shade600, fontSize: 12),
        ),
        onTap: () {
          _openScanInResults(scan);
        },
      ),
    );
  }

  Widget _buildImageFromBase64(String base64String) {
    try {
      final imageBytes = base64Decode(base64String);
      return Image.memory(
        imageBytes,
        width: 60,
        height: 60,
        fit: BoxFit.cover,
        errorBuilder: (context, error, stackTrace) {
          return const Icon(Icons.image, size: 60);
        },
      );
    } catch (e) {
      return const Icon(Icons.image, size: 60);
    }
  }

  void _openScanInResults(ScanResult scan) {
    // Reconstruct like history page
    List<File> originalImages = [];
    List<Map<String, dynamic>> analysisResults = [];
    try {
      final processedData = jsonDecode(scan.processedImageBase64 ?? '{}');
      if (processedData is Map<String, dynamic>) {
        final originalImagePaths = processedData['original_images'] as List?;
        if (originalImagePaths != null) {
          for (var path in originalImagePaths) {
            final file = File(path.toString());
            if (file.existsSync()) originalImages.add(file);
          }
        }
        final results = processedData['results'] as List?;
        if (results != null) {
          analysisResults = results.cast<Map<String, dynamic>>();
        }
      }
    } catch (_) {}
    if (originalImages.isEmpty && scan.imagePath != null) {
      final file = File(scan.imagePath!);
      if (file.existsSync()) originalImages.add(file);
    }
    final scanData = {
      'model': scan.model,
      'company': scan.company,
      'age': scan.age,
      'condition': scan.condition,
      'numberPlate': scan.numberPlate,
    };
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => ResultsPage(
          originalImages: originalImages.isNotEmpty
              ? originalImages
              : [File(scan.imagePath ?? '')],
          scanData: scanData,
          analysisResults: analysisResults.isNotEmpty
              ? analysisResults
              : [
                  {
                    'total_detections': scan.damageCount,
                    'detections': jsonDecode(scan.severity),
                  },
                ],
          scanId: scan.id,
        ),
      ),
    );
  }
}
