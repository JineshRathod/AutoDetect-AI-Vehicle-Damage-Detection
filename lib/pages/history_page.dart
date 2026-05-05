import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:path_provider/path_provider.dart';
import '../models/scan_result.dart';
import '../services/database_helper.dart';
import 'results_page.dart';

class HistoryPage extends StatefulWidget {
  const HistoryPage({super.key});

  @override
  State<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends State<HistoryPage> {
  final DatabaseHelper _dbHelper = DatabaseHelper.instance;
  List<ScanResult> _allScans = [];
  List<ScanResult> _filteredScans = [];
  bool _isLoading = true;
  String _searchQuery = '';
  DateTime? _selectedStartDate;
  DateTime? _selectedEndDate;

  Future<void> _confirmDelete(ScanResult scan) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete Scan'),
        content: Text(
          'Are you sure you want to delete the scan for ${scan.model}?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirmed == true && scan.id != null) {
      try {
        await _dbHelper.deleteScan(scan.id!);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Scan deleted successfully')),
          );
          _loadScans(); // Reload the list
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text('Error deleting scan: $e')));
        }
      }
    }
  }

  @override
  void initState() {
    super.initState();
    _loadScans();
  }

  Future<void> _loadScans() async {
    setState(() {
      _isLoading = true;
    });

    try {
      final scans = await _dbHelper.getAllScans();
      setState(() {
        _allScans = scans;
        _filteredScans = scans;
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Error loading scans: $e')));
      }
    } finally {
      setState(() {
        _isLoading = false;
      });
    }
  }

  void _filterScans() {
    setState(() {
      _filteredScans = _allScans.where((scan) {
        // Search query filter
        if (_searchQuery.isNotEmpty) {
          final query = _searchQuery.toLowerCase();
          if (!scan.model.toLowerCase().contains(query) &&
              !scan.company.toLowerCase().contains(query)) {
            return false;
          }
        }

        // Date range filter
        if (_selectedStartDate != null || _selectedEndDate != null) {
          try {
            final scanDate = DateTime.parse(scan.createdAt);
            if (_selectedStartDate != null &&
                scanDate.isBefore(_selectedStartDate!)) {
              return false;
            }
            if (_selectedEndDate != null &&
                scanDate.isAfter(
                  _selectedEndDate!.add(const Duration(days: 1)),
                )) {
              return false;
            }
          } catch (e) {
            // Skip if date parsing fails
          }
        }

        return true;
      }).toList();
    });
  }

  Future<void> _selectDateRange(BuildContext context) async {
    final DateTimeRange? picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
      initialDateRange: _selectedStartDate != null && _selectedEndDate != null
          ? DateTimeRange(start: _selectedStartDate!, end: _selectedEndDate!)
          : null,
    );

    if (picked != null) {
      setState(() {
        _selectedStartDate = picked.start;
        _selectedEndDate = picked.end;
      });
      _filterScans();
    }
  }

  void _clearFilters() {
    setState(() {
      _searchQuery = '';
      _selectedStartDate = null;
      _selectedEndDate = null;
    });
    _filterScans();
  }

  void _navigateToScanDetails(ScanResult scan) {
    // Parse stored data to reconstruct for ResultsPage
    List<File> originalImages = [];
    List<Map<String, dynamic>> analysisResults = [];

    try {
      final processedData = jsonDecode(scan.processedImageBase64 ?? '{}');
      if (processedData is Map<String, dynamic>) {
        // Get original image paths
        final originalImagePaths = processedData['original_images'] as List?;
        if (originalImagePaths != null) {
          for (var path in originalImagePaths) {
            try {
              final file = File(path.toString());
              if (file.existsSync()) {
                originalImages.add(file);
              }
            } catch (e) {
              // Skip if file doesn't exist
            }
          }
        }

        // Get analysis results
        final results = processedData['results'] as List?;
        if (results != null) {
          analysisResults = results.cast<Map<String, dynamic>>();
        }
      }
    } catch (e) {
      // If parsing fails, try to use annotated images directly
      try {
        final processedData = jsonDecode(scan.processedImageBase64 ?? '{}');
        if (processedData is Map<String, dynamic>) {
          final annotatedImages = processedData['annotated_images'] as List?;
          if (annotatedImages != null) {
            for (int i = 0; i < annotatedImages.length; i++) {
              final base64Image = annotatedImages[i] as String;
              // Create a temporary file or use memory
              // For now, we'll create placeholder files
              analysisResults.add({
                'annotated_image_base64': base64Image,
                'total_detections': scan.damageCount,
                'detections': jsonDecode(scan.severity),
              });
            }
          }
        }
      } catch (e2) {
        // Fallback: create a single result entry
        analysisResults.add({
          'total_detections': scan.damageCount,
          'detections': jsonDecode(scan.severity),
        });
      }
    }

    // If no images found, create placeholder
    if (originalImages.isEmpty && scan.imagePath != null) {
      try {
        final file = File(scan.imagePath!);
        if (file.existsSync()) {
          originalImages.add(file);
        }
      } catch (e) {
        // File doesn't exist
      }
    }

    final scanData = {
      'model': scan.model,
      'company': scan.company,
      'age': scan.age,
      'condition': scan.condition,
      'numberPlate': scan.numberPlate,
    };

    // Navigate to ResultsPage (same as after upload)
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => ResultsPage(
          originalImages: originalImages.isNotEmpty
              ? originalImages
              : [File(scan.imagePath ?? '')], // Fallback
          scanData: scanData,
          analysisResults: analysisResults.isNotEmpty
              ? analysisResults
              : [
                  {
                    'total_detections': scan.damageCount,
                    'detections': jsonDecode(scan.severity),
                  },
                ],
          scanId: scan.id, // prevent duplicate save
        ),
      ),
    );
  }

  Future<void> _exportScanAsPDF(ScanResult scan) async {
    try {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Generating PDF...')));
      }

      // Parse stored data
      List<Uint8List> imageBytesList = [];
      List<Map<String, dynamic>> analysisResults = [];

      try {
        final processedData = jsonDecode(scan.processedImageBase64 ?? '{}');
        if (processedData is Map<String, dynamic>) {
          final annotatedImages = processedData['annotated_images'] as List?;
          if (annotatedImages != null) {
            for (var base64Image in annotatedImages) {
              try {
                imageBytesList.add(base64Decode(base64Image.toString()));
              } catch (e) {
                // Skip invalid images
              }
            }
          }

          final results = processedData['results'] as List?;
          if (results != null) {
            analysisResults = results.cast<Map<String, dynamic>>();
          }
        }
      } catch (e) {
        // Fallback
        try {
          final severity = jsonDecode(scan.severity);
          analysisResults = [
            {'total_detections': scan.damageCount, 'detections': severity},
          ];
        } catch (e2) {
          analysisResults = [
            {'total_detections': scan.damageCount, 'detections': {}},
          ];
        }
      }

      final pdf = pw.Document();

      pdf.addPage(
        pw.MultiPage(
          pageFormat: PdfPageFormat.a4,
          build: (pw.Context context) {
            List<pw.Widget> content = [
              pw.Header(
                level: 0,
                child: pw.Text(
                  'AutoScan - Damage Detection Report',
                  style: pw.TextStyle(
                    fontSize: 24,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
              ),
              pw.SizedBox(height: 20),
              pw.Text(
                'Car Details',
                style: pw.TextStyle(
                  fontSize: 18,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
              pw.SizedBox(height: 10),
              pw.Text('Model: ${scan.model}'),
              pw.Text('Company: ${scan.company}'),
              pw.Text('Age: ${scan.age}'),
              pw.Text('Condition: ${scan.condition}'),
              if (scan.numberPlate != null && scan.numberPlate!.isNotEmpty)
                pw.Text('Number Plate: ${scan.numberPlate}'),
              pw.SizedBox(height: 20),
              pw.Text(
                'Damage Analysis Summary',
                style: pw.TextStyle(
                  fontSize: 18,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
              pw.SizedBox(height: 10),
              pw.Text('Total Images Analyzed: ${imageBytesList.length}'),
              pw.Text('Total Detections: ${scan.damageCount}'),
              pw.SizedBox(height: 10),
            ];

            // Add detection breakdown
            try {
              final severity =
                  jsonDecode(scan.severity) as Map<String, dynamic>;
              if (severity.isNotEmpty) {
                content.add(
                  pw.Text(
                    'Detection Breakdown:',
                    style: pw.TextStyle(fontWeight: pw.FontWeight.bold),
                  ),
                );
                severity.forEach((key, value) {
                  content.add(pw.Text('  $key: $value'));
                });
                content.add(pw.SizedBox(height: 20));
              }
            } catch (e) {
              // Skip if can't parse
            }

            // Add per-image details with images
            for (int i = 0; i < analysisResults.length; i++) {
              final result = analysisResults[i];
              content.addAll([
                pw.Text(
                  'Image ${i + 1}',
                  style: pw.TextStyle(
                    fontSize: 16,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
                pw.SizedBox(height: 5),
                pw.Text(
                  'Detections: ${result['total_detections'] ?? scan.damageCount}',
                ),
                if (result['detections'] != null) ...[
                  pw.SizedBox(height: 5),
                  ...(result['detections'] as Map<String, dynamic>).entries.map(
                    (entry) => pw.Text('  ${entry.key}: ${entry.value}'),
                  ),
                ],
                pw.SizedBox(height: 10),
              ]);

              // Add image if available
              if (i < imageBytesList.length && imageBytesList[i].isNotEmpty) {
                try {
                  content.add(
                    pw.Image(
                      pw.MemoryImage(imageBytesList[i]),
                      width: 400,
                      fit: pw.BoxFit.contain,
                    ),
                  );
                } catch (e) {
                  content.add(pw.Text('Image could not be loaded'));
                }
              }

              content.add(pw.SizedBox(height: 15));
            }

            content.add(
              pw.Text(
                'Report Generated: ${DateTime.now().toString().split('.')[0]}',
                style: pw.TextStyle(fontSize: 10),
              ),
            );

            return content;
          },
        ),
      );

      // Save PDF to device storage
      final bytes = await pdf.save();
      final directory = await getApplicationDocumentsDirectory();
      final timestamp = DateFormat('yyyyMMdd_HHmmss').format(DateTime.now());
      final fileName = 'AutoScan_Report_${scan.model}_$timestamp.pdf';
      final file = File('${directory.path}/$fileName');
      await file.writeAsBytes(bytes);

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('PDF saved: $fileName'),
            duration: const Duration(seconds: 3),
            action: SnackBarAction(
              label: 'OK',
              onPressed: () {},
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Error generating PDF: $e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Scan History')),
      body: Column(
        children: [
          // Search and Filter Section
          Padding(
            padding: const EdgeInsets.all(16.0),
            child: Column(
              children: [
                TextField(
                  decoration: InputDecoration(
                    labelText: 'Search by model or company',
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: _searchQuery.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear),
                            onPressed: () {
                              setState(() {
                                _searchQuery = '';
                              });
                              _filterScans();
                            },
                          )
                        : null,
                    border: const OutlineInputBorder(),
                  ),
                  onChanged: (value) {
                    setState(() {
                      _searchQuery = value;
                    });
                    _filterScans();
                  },
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => _selectDateRange(context),
                        icon: const Icon(Icons.date_range),
                        label: Text(
                          _selectedStartDate != null && _selectedEndDate != null
                              ? '${DateFormat('MMM d').format(_selectedStartDate!)} - ${DateFormat('MMM d').format(_selectedEndDate!)}'
                              : 'Filter by Date',
                        ),
                      ),
                    ),
                    if (_selectedStartDate != null || _selectedEndDate != null)
                      IconButton(
                        icon: const Icon(Icons.clear),
                        onPressed: _clearFilters,
                        tooltip: 'Clear filters',
                      ),
                  ],
                ),
              ],
            ),
          ),
          // Scans List
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator())
                : _filteredScans.isEmpty
                ? Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.history,
                          size: 64,
                          color: Colors.grey.shade400,
                        ),
                        const SizedBox(height: 16),
                        Text(
                          _allScans.isEmpty
                              ? 'No scans yet'
                              : 'No scans match your filters',
                          style: TextStyle(
                            color: Colors.grey.shade600,
                            fontSize: 16,
                          ),
                        ),
                      ],
                    ),
                  )
                : RefreshIndicator(
                    onRefresh: _loadScans,
                    child: ListView.builder(
                      itemCount: _filteredScans.length,
                      itemBuilder: (context, index) {
                        return _buildScanCard(_filteredScans[index]);
                      },
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildScanCard(ScanResult scan) {
    Uint8List? imageBytes;
    if (scan.processedImageBase64 != null &&
        scan.processedImageBase64!.isNotEmpty) {
      try {
        // Try to parse as JSON first (new format)
        final decoded = jsonDecode(scan.processedImageBase64!);
        if (decoded is Map<String, dynamic>) {
          final annotatedImages = decoded['annotated_images'] as List?;
          if (annotatedImages != null && annotatedImages.isNotEmpty) {
            imageBytes = base64Decode(annotatedImages[0] as String);
          } else {
            // Fallback to direct base64 decode (old format)
            imageBytes = base64Decode(scan.processedImageBase64!);
          }
        } else {
          // Direct base64 string (old format)
          imageBytes = base64Decode(scan.processedImageBase64!);
        }
      } catch (e) {
        // Handle decode error
        print('Error decoding image: $e');
      }
    }

    final dateFormat = DateFormat('MMM d, y • h:mm a');
    DateTime? scanDate;
    try {
      scanDate = DateTime.parse(scan.createdAt);
    } catch (e) {
      // Handle parse error
    }

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: ListTile(
        leading: imageBytes != null
            ? ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Image.memory(
                  imageBytes,
                  width: 60,
                  height: 60,
                  fit: BoxFit.cover,
                ),
              )
            : (scan.imagePath != null && scan.imagePath!.isNotEmpty && File(scan.imagePath!).existsSync())
                ? ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Image.file(
                      File(scan.imagePath!),
                      width: 60,
                      height: 60,
                      fit: BoxFit.cover,
                    ),
                  )
                : const Icon(Icons.image, size: 60),
        title: Text(
          scan.model,
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${scan.company} • ${scan.damageCount} damages'),
            if (scanDate != null)
              Text(
                dateFormat.format(scanDate),
                style: TextStyle(color: Colors.grey.shade600, fontSize: 12),
              ),
          ],
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              icon: const Icon(Icons.picture_as_pdf, color: Colors.blue),
              onPressed: () => _exportScanAsPDF(scan),
              tooltip: 'Export PDF',
            ),
            IconButton(
              icon: const Icon(Icons.delete, color: Colors.red),
              onPressed: () => _confirmDelete(scan),
              tooltip: 'Delete scan',
            ),
          ],
        ),
        onTap: () {
          _navigateToScanDetails(scan);
        },
      ),
    );
  }
}
