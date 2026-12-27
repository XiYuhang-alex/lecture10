import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // 桌面端（Windows）用 FFI 实现：API 与移动端 sqflite 完全一致
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  final SharedPreferences prefs = await SharedPreferences.getInstance();
  final bool dark = prefs.getBool('darkMode') ?? false; // 默认值兜底

  runApp(
    ChangeNotifierProvider<ThemeController>(
      create: (_) => ThemeController(prefs, dark),
      child: const LocalStoreApp(),
    ),
  );
}

/// 主题记忆：shared_preferences 存一个 bool，重启后读回
class ThemeController extends ChangeNotifier {
  ThemeController(this._prefs, this.dark);

  final SharedPreferences _prefs;
  bool dark;

  Future<void> toggle() async {
    dark = !dark;
    notifyListeners();
    await _prefs.setBool('darkMode', dark);
  }
}

class LocalStoreApp extends StatelessWidget {
  const LocalStoreApp({super.key});

  @override
  Widget build(BuildContext context) {
    final ThemeController theme = context.watch<ThemeController>();
    return MaterialApp(
      title: 'local_store',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF00897B)),
        useMaterial3: true,
      ),
      darkTheme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF00897B),
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
      ),
      themeMode: theme.dark ? ThemeMode.dark : ThemeMode.light,
      home: const NotesPage(),
    );
  }
}

class Note {
  const Note({
    this.id,
    required this.title,
    required this.body,
    required this.pinned,
    required this.updatedAt,
  });

  final int? id;
  final String title;
  final String body;
  final bool pinned;
  final DateTime updatedAt;

  Map<String, Object?> toMap() => <String, Object?>{
        'title': title,
        'body': body,
        'pinned': pinned ? 1 : 0,
        'updatedAt': updatedAt.toIso8601String(),
      };

  factory Note.fromMap(Map<String, Object?> m) => Note(
        id: m['id'] as int?,
        title: m['title'] as String? ?? '',
        body: m['body'] as String? ?? '',
        pinned: (m['pinned'] as int? ?? 0) == 1,
        updatedAt: DateTime.tryParse('${m['updatedAt']}') ?? DateTime.now(),
      );
}

class NotesDb {
  Database? _db;

  Future<Database> _open() async {
    if (_db != null) return _db!;
    _db = await openDatabase(
      p.join(await getDatabasesPath(), 'notes.db'),
      version: 1,
      onCreate: (Database db, int v) => db.execute(
        'CREATE TABLE notes('
        'id INTEGER PRIMARY KEY AUTOINCREMENT, '
        'title TEXT NOT NULL, '
        'body TEXT, '
        'pinned INT DEFAULT 0, '
        'updatedAt TEXT)',
      ),
    );
    return _db!;
  }

  /// 首次运行写入三条示例备忘，便于演示（数据仅本机）
  Future<void> seedIfEmpty() async {
    final Database db = await _open();
    final int n = Sqflite.firstIntValue(
          await db.rawQuery('SELECT COUNT(*) FROM notes'),
        ) ??
        0;
    if (n > 0) return;
    final List<Map<String, Object?>> rows = <Map<String, Object?>>[
      Note(
        title: '买书',
        body: '《Flutter实战》第 11 章：文件与网络',
        pinned: true,
        updatedAt: DateTime.now(),
      ).toMap(),
      Note(
        title: '周会纪要',
        body: '本周完成课堂作业十；下周验收阶段作业三',
        pinned: false,
        updatedAt: DateTime.now().subtract(const Duration(hours: 3)),
      ).toMap(),
      Note(
        title: '健身计划',
        body: '周一三五跑步 3km，睡前拉伸',
        pinned: false,
        updatedAt: DateTime.now().subtract(const Duration(days: 1)),
      ).toMap(),
    ];
    for (final Map<String, Object?> r in rows) {
      await db.insert('notes', r);
    }
  }

  Future<List<Note>> query({String keyword = ''}) async {
    final Database db = await _open();
    final String kw = keyword.trim();
    final List<Map<String, Object?>> rows = kw.isEmpty
        ? await db.query('notes', orderBy: 'pinned DESC, updatedAt DESC')
        // 参数化查询：输入只是值，成不了 SQL 代码
        : await db.query(
            'notes',
            where: "title LIKE ? OR body LIKE ?",
            whereArgs: <Object?>['%$kw%', '%$kw%'],
            orderBy: 'pinned DESC, updatedAt DESC',
          );
    return rows.map(Note.fromMap).toList();
  }

  Future<int> insert(Note note) async {
    final Database db = await _open();
    return db.insert('notes', note.toMap());
  }

  Future<int> update(Note note) async {
    final Database db = await _open();
    return db.update(
      'notes',
      note.toMap(),
      where: 'id = ?',
      whereArgs: <Object?>[note.id],
    );
  }

  Future<int> delete(int id) async {
    final Database db = await _open();
    return db.delete('notes', where: 'id = ?', whereArgs: <Object?>[id]);
  }

  Future<int> togglePinned(Note note) async {
    final Database db = await _open();
    return db.update(
      'notes',
      <String, Object?>{'pinned': note.pinned ? 0 : 1},
      where: 'id = ?',
      whereArgs: <Object?>[note.id],
    );
  }
}

class NotesPage extends StatefulWidget {
  const NotesPage({super.key});

  @override
  State<NotesPage> createState() => _NotesPageState();
}

class _NotesPageState extends State<NotesPage> {
  final NotesDb _db = NotesDb();
  final TextEditingController _searchCtrl = TextEditingController();
  String _keyword = '';
  bool _searching = false;
  bool _ready = false;
  List<Note> _notes = <Note>[];

  @override
  void initState() {
    super.initState();
    _boot();
  }

  Future<void> _boot() async {
    await _db.seedIfEmpty();
    await _reload();
  }

  Future<void> _reload() async {
    final List<Note> list = await _db.query(keyword: _keyword);
    if (!mounted) return;
    setState(() {
      _notes = list;
      _ready = true;
    });
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _exportJson() async {
    final Directory dir = await getApplicationDocumentsDirectory();
    final File f = File(p.join(dir.path, 'notes_export.json'));
    final List<Map<String, Object?>> data =
        _notes.map((Note n) => <String, Object?>{...n.toMap(), 'id': n.id}).toList();
    await f.writeAsString(const JsonEncoder.withIndent('  ').convert(data));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('已导出 ${data.length} 条到 ${f.path}')),
    );
  }

  Future<void> _openEditor([Note? note]) async {
    final bool? saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(builder: (_) => NoteEditorPage(note: note)),
    );
    if (saved == true) {
      await _reload();
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool dark = context.watch<ThemeController>().dark;
    return Scaffold(
      appBar: AppBar(
        title: const Text('local_store · 备忘录'),
        actions: <Widget>[
          IconButton(
            tooltip: _searching ? '关闭搜索' : '搜索',
            icon: Icon(_searching ? Icons.close : Icons.search),
            onPressed: () => setState(() {
              _searching = !_searching;
              if (!_searching) {
                _searchCtrl.clear();
                _keyword = '';
                _reload();
              }
            }),
          ),
          IconButton(
            tooltip: dark ? '切换浅色' : '切换深色',
            icon: Icon(dark ? Icons.light_mode : Icons.dark_mode),
            onPressed: () => context.read<ThemeController>().toggle(),
          ),
          PopupMenuButton<String>(
            onSelected: (String v) {
              if (v == 'export') _exportJson();
            },
            itemBuilder: (_) => const <PopupMenuEntry<String>>[
              PopupMenuItem<String>(value: 'export', child: Text('导出 JSON 到应用文档目录')),
            ],
          ),
        ],
      ),
      body: Column(
        children: <Widget>[
          if (_searching)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
              child: TextField(
                controller: _searchCtrl,
                autofocus: true,
                decoration: const InputDecoration(
                  hintText: '按关键词搜索标题或内容',
                  prefixIcon: Icon(Icons.search),
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                onChanged: (String v) {
                  _keyword = v;
                  _reload();
                },
              ),
            ),
          Expanded(
            child: !_ready
                ? const Center(child: CircularProgressIndicator())
                : _notes.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Icon(Icons.search_off,
                                size: 48,
                                color: Theme.of(context)
                                    .colorScheme
                                    .onSurfaceVariant),
                            const SizedBox(height: 10),
                            Text(
                              _keyword.isEmpty
                                  ? '还没有备忘录，点右下角"+"新增'
                                  : '没有匹配"$_keyword"的备忘录，换个关键词试试',
                              style: TextStyle(
                                color: Theme.of(context)
                                    .colorScheme
                                    .onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      )
                    : ListView.builder(
                        itemCount: _notes.length,
                        itemBuilder: (BuildContext ctx, int i) {
                          final Note n = _notes[i];
                          return Card(
                            margin: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 5),
                            child: ListTile(
                              leading: IconButton(
                                tooltip: n.pinned ? '取消置顶' : '置顶',
                                icon: Icon(
                                  n.pinned ? Icons.push_pin : Icons.push_pin_outlined,
                                  color: n.pinned ? Colors.orange : null,
                                ),
                                onPressed: () async {
                                  await _db.togglePinned(n);
                                  await _reload();
                                },
                              ),
                              title: Text(n.title),
                              subtitle: Text(
                                '${n.body}\n${n.updatedAt.toString().substring(0, 16)}',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                              isThreeLine: true,
                              trailing: PopupMenuButton<String>(
                                onSelected: (String v) async {
                                  if (v == 'edit') {
                                    await _openEditor(n);
                                  } else if (v == 'delete') {
                                    await _db.delete(n.id!);
                                    await _reload();
                                  }
                                },
                                itemBuilder: (_) => const <PopupMenuEntry<String>>[
                                  PopupMenuItem<String>(
                                      value: 'edit', child: Text('编辑')),
                                  PopupMenuItem<String>(
                                      value: 'delete', child: Text('删除')),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openEditor(),
        icon: const Icon(Icons.add),
        label: const Text('新增'),
      ),
    );
  }
}

class NoteEditorPage extends StatefulWidget {
  const NoteEditorPage({super.key, this.note});

  final Note? note;

  @override
  State<NoteEditorPage> createState() => _NoteEditorPageState();
}

class _NoteEditorPageState extends State<NoteEditorPage> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final NotesDb _db = NotesDb();
  late final TextEditingController _titleCtrl =
      TextEditingController(text: widget.note?.title ?? '');
  late final TextEditingController _bodyCtrl =
      TextEditingController(text: widget.note?.body ?? '');

  @override
  void dispose() {
    _titleCtrl.dispose();
    _bodyCtrl.dispose();
    super.dispose();
  }

  String? _validateTitle(String? v) {
    final String s = (v ?? '').trim();
    if (s.isEmpty) return '必填：标题不能为空';
    if (s.length > 20) return '长度：标题不超过 20 字（当前 ${s.length}）';
    return null;
  }

  String? _validateBody(String? v) {
    final String s = (v ?? '').trim();
    if (s.isEmpty) return '必填：内容不能为空';
    return null;
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final Note note = Note(
      id: widget.note?.id,
      title: _titleCtrl.text.trim(),
      body: _bodyCtrl.text.trim(),
      pinned: widget.note?.pinned ?? false,
      updatedAt: DateTime.now(),
    );
    if (note.id == null) {
      await _db.insert(note);
    } else {
      await _db.update(note);
    }
    if (!mounted) return;
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.note == null ? '新增备忘录' : '编辑备忘录')),
      body: Form(
        key: _formKey,
        autovalidateMode: AutovalidateMode.onUserInteraction,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: <Widget>[
            TextFormField(
              controller: _titleCtrl,
              decoration: const InputDecoration(
                labelText: '标题',
                border: OutlineInputBorder(),
              ),
              validator: _validateTitle,
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _bodyCtrl,
              minLines: 4,
              maxLines: 8,
              decoration: const InputDecoration(
                labelText: '内容',
                border: OutlineInputBorder(),
                alignLabelWithHint: true,
              ),
              validator: _validateBody,
            ),
            const SizedBox(height: 18),
            FilledButton.icon(
              onPressed: _save,
              icon: const Icon(Icons.save),
              label: const Text('保存（写入 sqflite）'),
            ),
          ],
        ),
      ),
    );
  }
}
