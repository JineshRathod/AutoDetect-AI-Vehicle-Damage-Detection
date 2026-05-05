import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:path_provider/path_provider.dart';
import 'package:file_picker/file_picker.dart';
import 'package:open_filex/open_filex.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/scan_result.dart';
import '../services/database_helper.dart';

class ResultsPage extends StatefulWidget {
  final List<File> originalImages;
  final Map<String, dynamic> scanData;
  final List<Map<String, dynamic>> analysisResults;
  final int?
  scanId; // If present, this page is opened from history and must not auto-save

  const ResultsPage({
    super.key,
    required this.originalImages,
    required this.scanData,
    required this.analysisResults,
    this.scanId,
  });

  @override
  State<ResultsPage> createState() => _ResultsPageState();
}

class _ResultsPageState extends State<ResultsPage> {
  final DatabaseHelper _dbHelper = DatabaseHelper.instance;
  bool _isSaving = false;
  bool _hasAutoSaved = false;

  // Calculate total detections across all images
  int get _totalDetections {
    int total = 0;
    for (var result in widget.analysisResults) {
      total += result['total_detections'] as int? ?? 0;
    }
    return total;
  }

  // Aggregate all detections
  Map<String, int> get _allDetections {
    Map<String, int> aggregated = {};
    for (var result in widget.analysisResults) {
      final detections = result['detections'] as Map<String, dynamic>? ?? {};
      detections.forEach((key, value) {
        aggregated[key] = (aggregated[key] ?? 0) + (value as int? ?? 0);
      });
    }
    return aggregated;
  }

  @override
  void initState() {
    super.initState();
    // Auto-save on load
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _autoSaveToHistory();
    });
  }

  Future<void> _autoSaveToHistory() async {
    // Skip auto-save when opened from history (scanId is present)
    if (widget.scanId != null) {
      _hasAutoSaved = true;
      return;
    }
    if (_hasAutoSaved) return;

    setState(() {
      _isSaving = true;
    });

    try {
      // Extract annotated images from backend response
      final List<String> annotatedImageBase64List = [];
      for (var result in widget.analysisResults) {
        final annotatedImage = result['annotated_image_base64'] as String?;
        if (annotatedImage != null && annotatedImage.isNotEmpty) {
          annotatedImageBase64List.add(annotatedImage);
        }
      }

      // If no annotated images, use original images as fallback
      if (annotatedImageBase64List.isEmpty) {
        for (var imageFile in widget.originalImages) {
          final bytes = await imageFile.readAsBytes();
          annotatedImageBase64List.add(base64Encode(bytes));
        }
      }

      // Persist a preview annotated image to file and use that path in history
      String previewAnnotatedPath = widget.originalImages.isNotEmpty
          ? widget.originalImages.first.path
          : '';
      try {
        if (annotatedImageBase64List.isNotEmpty) {
          final bytes = base64Decode(annotatedImageBase64List.first);
          final dir = await getApplicationDocumentsDirectory();
          final ts = DateFormat('yyyyMMdd_HHmmss').format(DateTime.now());
          final file = File('${dir.path}/autoscan_annotated_$ts.jpg');
          await file.writeAsBytes(bytes, flush: true);
          previewAnnotatedPath = file.path;
        }
      } catch (_) {
        // keep original path if writing fails
      }

      final scanResult = ScanResult(
        model: widget.scanData['model'] as String,
        company: widget.scanData['company'] as String,
        age: widget.scanData['age'] as String,
        condition: widget.scanData['condition'] as String,
        numberPlate: widget.scanData['numberPlate'] as String?,
        imagePath: previewAnnotatedPath,
        processedImageBase64: jsonEncode({
          'annotated_images': annotatedImageBase64List,
          'original_images': widget.originalImages.map((f) => f.path).toList(),
          'results': widget.analysisResults,
        }),
        damageCount: _totalDetections,
        severity: jsonEncode(_allDetections),
        createdAt: DateTime.now().toIso8601String(),
      );

      await _dbHelper.insertScanResult(scanResult);
      _hasAutoSaved = true;

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Results saved automatically!'),
            duration: Duration(seconds: 2),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Error saving: $e')));
      }
    } finally {
      if (mounted) {
        setState(() {
          _isSaving = false;
        });
      }
    }
  }

  void _showImagePreview(int index, String? annotatedImageBase64) {
    showDialog(
      context: context,
      builder: (context) => Dialog(
        backgroundColor: Colors.transparent,
        child: Stack(
          children: [
            Center(
              child: InteractiveViewer(
                minScale: 0.5,
                maxScale: 4.0,
                child:
                    annotatedImageBase64 != null &&
                        annotatedImageBase64.isNotEmpty
                    ? Image.memory(
                        base64Decode(annotatedImageBase64),
                        fit: BoxFit.contain,
                      )
                    : Image.file(
                        widget.originalImages[index],
                        fit: BoxFit.contain,
                      ),
              ),
            ),
            Positioned(
              top: 40,
              right: 20,
              child: IconButton(
                icon: const Icon(Icons.close, color: Colors.white, size: 30),
                onPressed: () => Navigator.pop(context),
                style: IconButton.styleFrom(backgroundColor: Colors.black54),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _exportAsPDF() async {
    try {
      // Show loading indicator
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Generating PDF...')));
      }

      // Prepare images
      final List<Uint8List> imageBytesList = [];
      for (int i = 0; i < widget.analysisResults.length; i++) {
        final result = widget.analysisResults[i];
        final annotatedImageBase64 =
            result['annotated_image_base64'] as String?;

        if (annotatedImageBase64 != null && annotatedImageBase64.isNotEmpty) {
          try {
            imageBytesList.add(base64Decode(annotatedImageBase64));
          } catch (e) {
            // Fallback to original image
            try {
              final imageBytes = await widget.originalImages[i].readAsBytes();
              imageBytesList.add(imageBytes);
            } catch (e2) {
              imageBytesList.add(Uint8List(0)); // Empty placeholder
            }
          }
        } else {
          try {
            final imageBytes = await widget.originalImages[i].readAsBytes();
            imageBytesList.add(imageBytes);
          } catch (e) {
            imageBytesList.add(Uint8List(0)); // Empty placeholder
          }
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
              pw.Text('Model: ${widget.scanData['model']}'),
              pw.Text('Company: ${widget.scanData['company']}'),
              pw.Text('Age: ${widget.scanData['age']}'),
              pw.Text('Condition: ${widget.scanData['condition']}'),
              if (widget.scanData['numberPlate'] != null)
                pw.Text('Number Plate: ${widget.scanData['numberPlate']}'),
              pw.SizedBox(height: 20),
              pw.Text(
                'Damage Analysis Summary',
                style: pw.TextStyle(
                  fontSize: 18,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
              pw.SizedBox(height: 10),
              pw.Text('Total Images Analyzed: ${widget.originalImages.length}'),
              pw.Text('Total Detections: $_totalDetections'),
              pw.SizedBox(height: 10),
              if (_allDetections.isNotEmpty) ...[
                pw.Text(
                  'Detection Breakdown:',
                  style: pw.TextStyle(fontWeight: pw.FontWeight.bold),
                ),
                ..._allDetections.entries.map(
                  (entry) => pw.Text('  ${entry.key}: ${entry.value}'),
                ),
              ],
              pw.SizedBox(height: 20),
            ];

            // Add per-image details with images
            for (int i = 0; i < widget.analysisResults.length; i++) {
              final result = widget.analysisResults[i];

              content.addAll([
                pw.Text(
                  'Image ${i + 1}',
                  style: pw.TextStyle(
                    fontSize: 16,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
                pw.SizedBox(height: 5),
                pw.Text('Detections: ${result['total_detections'] ?? 0}'),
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

      // Determine save directory: use saved preference if exists; else ask once and persist
      final timestamp = DateFormat('yyyyMMdd_HHmmss').format(DateTime.now());
      final fileName = 'AutoScan_Report_$timestamp.pdf';
      final prefs = await SharedPreferences.getInstance();
      String? saveDir = prefs.getString('pdf_save_dir');
      if (saveDir == null || saveDir.isEmpty) {
        String? initialDir;
        try {
          final downloadsDirs = await getExternalStorageDirectories(
            type: StorageDirectory.downloads,
          );
          if (downloadsDirs != null && downloadsDirs.isNotEmpty) {
            initialDir = downloadsDirs.first.path;
          }
        } catch (_) {}
        final pickedDir = await FilePicker.platform.getDirectoryPath(
          dialogTitle: 'Select folder to save PDF',
          initialDirectory: initialDir,
        );
        saveDir = pickedDir ?? (await getApplicationDocumentsDirectory()).path;
        await prefs.setString('pdf_save_dir', saveDir);
      }

      final bytes = await pdf.save();
      final file = File('$saveDir/$fileName');
      await file.writeAsBytes(bytes);

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('PDF saved: $fileName'),
            duration: const Duration(seconds: 3),
            action: SnackBarAction(label: 'OK', onPressed: () {}),
          ),
        );
        // Open the PDF
        await OpenFilex.open(file.path);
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
      appBar: AppBar(
        title: const Text('Analysis Results'),
        elevation: 0,
        actions: [
          if (_isSaving)
            const Padding(
              padding: EdgeInsets.all(16.0),
              child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          IconButton(
            icon: const Icon(Icons.picture_as_pdf),
            onPressed: _exportAsPDF,
            tooltip: 'Export PDF',
          ),
        ],
      ),
      body: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Theme.of(context).primaryColor.withOpacity(0.05),
              Theme.of(context).scaffoldBackgroundColor,
            ],
          ),
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Summary Card
              Card(
                elevation: 4,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    gradient: LinearGradient(
                      colors: [
                        Theme.of(context).primaryColor,
                        Theme.of(context).primaryColor.withOpacity(0.7),
                      ],
                    ),
                  ),
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    children: [
                      const Icon(
                        Icons.check_circle,
                        color: Colors.white,
                        size: 48,
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        'Analysis Complete',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 24,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 16),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceAround,
                        children: [
                          _buildStatItem(
                            'Images',
                            widget.originalImages.length.toString(),
                            Icons.photo_library,
                          ),
                          _buildStatItem(
                            'Detections',
                            _totalDetections.toString(),
                            Icons.search,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              // Detection Breakdown
              if (_allDetections.isNotEmpty) ...[
                Card(
                  elevation: 2,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(16.0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.analytics,
                              color: Theme.of(context).primaryColor,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'Detection Breakdown',
                              style: Theme.of(context).textTheme.titleLarge
                                  ?.copyWith(fontWeight: FontWeight.bold),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        ..._allDetections.entries.map(
                          (entry) => Padding(
                            padding: const EdgeInsets.only(bottom: 12.0),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Row(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.all(8),
                                      decoration: BoxDecoration(
                                        color: Theme.of(
                                          context,
                                        ).primaryColor.withOpacity(0.1),
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: Text(
                                        entry.key
                                            .replaceAll('_', ' ')
                                            .toUpperCase(),
                                        style: TextStyle(
                                          fontWeight: FontWeight.bold,
                                          color: Theme.of(context).primaryColor,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                Text(
                                  entry.value.toString(),
                                  style: const TextStyle(
                                    fontSize: 20,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
              ],
              // Images Grid
              Card(
                elevation: 2,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(16.0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.photo_library,
                            color: Theme.of(context).primaryColor,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            'Analyzed Images (${widget.originalImages.length})',
                            style: Theme.of(context).textTheme.titleLarge
                                ?.copyWith(fontWeight: FontWeight.bold),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      GridView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        gridDelegate:
                            const SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: 2,
                              crossAxisSpacing: 12,
                              mainAxisSpacing: 12,
                              childAspectRatio: 1,
                            ),
                        itemCount: widget.originalImages.length,
                        itemBuilder: (context, index) {
                          final result = widget.analysisResults[index];
                          final detections = result['total_detections'] ?? 0;
                          final annotatedImageBase64 =
                              result['annotated_image_base64'] as String?;

                          return GestureDetector(
                            onTap: () =>
                                _showImagePreview(index, annotatedImageBase64),
                            child: Stack(
                              children: [
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(12),
                                  child:
                                      annotatedImageBase64 != null &&
                                          annotatedImageBase64.isNotEmpty
                                      ? Image.memory(
                                          base64Decode(annotatedImageBase64),
                                          fit: BoxFit.cover,
                                          width: double.infinity,
                                          height: double.infinity,
                                        )
                                      : Image.file(
                                          widget.originalImages[index],
                                          fit: BoxFit.cover,
                                          width: double.infinity,
                                          height: double.infinity,
                                        ),
                                ),
                                Positioned(
                                  bottom: 0,
                                  left: 0,
                                  right: 0,
                                  child: Container(
                                    padding: const EdgeInsets.all(8),
                                    decoration: BoxDecoration(
                                      color: Colors.black.withOpacity(0.7),
                                      borderRadius: const BorderRadius.only(
                                        bottomLeft: Radius.circular(12),
                                        bottomRight: Radius.circular(12),
                                      ),
                                    ),
                                    child: Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        const Icon(
                                          Icons.search,
                                          color: Colors.white,
                                          size: 16,
                                        ),
                                        const SizedBox(width: 4),
                                        Text(
                                          '$detections detections',
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              // Export Button
              ElevatedButton.icon(
                onPressed: _exportAsPDF,
                icon: const Icon(Icons.picture_as_pdf),
                label: const Text('Export as PDF'),
                style: ElevatedButton.styleFrom(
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

  Widget _buildStatItem(String label, String value, IconData icon) {
    return Column(
      children: [
        Icon(icon, color: Colors.white, size: 32),
        const SizedBox(height: 8),
        Text(
          value,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 24,
            fontWeight: FontWeight.bold,
          ),
        ),
        Text(
          label,
          style: const TextStyle(color: Colors.white70, fontSize: 12),
        ),
      ],
    );
  }
}
