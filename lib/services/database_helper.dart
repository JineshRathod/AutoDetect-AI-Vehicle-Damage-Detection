import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';
import '../models/scan_result.dart';

class DatabaseHelper {
  static final DatabaseHelper instance = DatabaseHelper._init();
  static Database? _database;

  DatabaseHelper._init();

  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDB('scans.db');
    return _database!;
  }

  Future<Database> _initDB(String filePath) async {
    final dbPath = await getDatabasesPath();
    final path = join(dbPath, filePath);

    return await openDatabase(path, version: 1, onCreate: _createDB);
  }

  Future<void> _createDB(Database db, int version) async {
    await db.execute('''
      CREATE TABLE scan_history (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        model TEXT NOT NULL,
        company TEXT NOT NULL,
        age TEXT NOT NULL,
        condition TEXT NOT NULL,
        numberPlate TEXT,
        imagePath TEXT,
        processedImageBase64 TEXT,
        damageCount INTEGER NOT NULL,
        severity TEXT NOT NULL,
        createdAt TEXT NOT NULL
      )
    ''');
  }

  Future<int> insertScanResult(ScanResult scan) async {
    final db = await database;
    return await db.insert('scan_history', scan.toMap());
  }

  Future<List<ScanResult>> getAllScans() async {
    final db = await database;
    final result = await db.query(
      'scan_history',
      columns: [
        'id',
        'model',
        'company',
        'age',
        'condition',
        'numberPlate',
        'imagePath',
        'damageCount',
        'severity',
        'createdAt',
      ],
      orderBy: 'createdAt DESC',
    );
    return result.map((map) => ScanResult.fromMap(map)).toList();
  }

  Future<ScanResult?> getScanById(int id) async {
    final db = await database;
    final result = await db.query(
      'scan_history',
      where: 'id = ?',
      whereArgs: [id],
    );
    if (result.isNotEmpty) {
      return ScanResult.fromMap(result.first);
    }
    return null;
  }

  Future<int> deleteScan(int id) async {
    final db = await database;
    return await db.delete('scan_history', where: 'id = ?', whereArgs: [id]);
  }

  Future<List<ScanResult>> getScansByDateRange(
    DateTime startDate,
    DateTime endDate,
  ) async {
    final db = await database;
    final result = await db.query(
      'scan_history',
      columns: [
        'id',
        'model',
        'company',
        'age',
        'condition',
        'numberPlate',
        'imagePath',
        'damageCount',
        'severity',
        'createdAt',
      ],
      where: 'createdAt >= ? AND createdAt <= ?',
      whereArgs: [startDate.toIso8601String(), endDate.toIso8601String()],
      orderBy: 'createdAt DESC',
    );
    return result.map((map) => ScanResult.fromMap(map)).toList();
  }

  Future<void> close() async {
    final db = await database;
    await db.close();
  }
}
