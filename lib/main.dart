import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:flutter_timezone/flutter_timezone.dart';

import 'package:google_mobile_ads/google_mobile_ads.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await _initTimezone();
  await NotificationService.instance.init();
  // Initialize AdMob SDK
  await MobileAds.instance.initialize();
  runApp(const TathkeerApp());
}

Future<void> _initTimezone() async {
  tzdata.initializeTimeZones();
  final String localTz = await FlutterTimezone.getLocalTimezone();
  tz.setLocalLocation(tz.getLocation(localTz));
}

class TathkeerApp extends StatelessWidget {
  const TathkeerApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Tathkeer',
      theme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: Colors.teal,
      ),
      home: const RemindersPage(),
    );
  }
}

class Reminder {
  final String id;
  String title;
  DateTime when;
  bool done;

  Reminder({
    required this.id,
    required this.title,
    required this.when,
    this.done = false,
  });

  factory Reminder.fromJson(Map<String, dynamic> j) => Reminder(
        id: j['id'] as String,
        title: j['title'] as String,
        when: DateTime.parse(j['when'] as String),
        done: j['done'] as bool? ?? false,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'when': when.toIso8601String(),
        'done': done,
      };
}

class ReminderStore {
  static const _fileName = 'reminders.json';
  List<Reminder> _items = [];

  Future<File> _file() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/$_fileName');
  }

  Future<void> load() async {
    try {
      final f = await _file();
      if (await f.exists()) {
        final content = await f.readAsString();
        final data = (jsonDecode(content) as List)
            .map((e) => Reminder.fromJson(e as Map<String, dynamic>))
            .toList();
        _items = data;
      }
    } catch (_) {
      _items = [];
    }
  }

  Future<void> save() async {
    final f = await _file();
    final content = jsonEncode(_items.map((e) => e.toJson()).toList());
    await f.writeAsString(content);
  }

  List<Reminder> all() => List.unmodifiable(_items);

  Future<void> add(Reminder r) async {
    _items.add(r);
    _items.sort((a, b) => a.when.compareTo(b.when));
    await save();
  }

  Future<void> update(Reminder r) async {
    final idx = _items.indexWhere((e) => e.id == r.id);
    if (idx != -1) _items[idx] = r;
    _items.sort((a, b) => a.when.compareTo(b.when));
    await save();
  }

  Future<void> toggleDone(String id, bool v) async {
    final idx = _items.indexWhere((e) => e.id == id);
    if (idx != -1) {
      _items[idx].done = v;
      await save();
    }
  }

  Future<void> remove(String id) async {
    _items.removeWhere((e) => e.id == id);
    await save();
  }
}

class RemindersPage extends StatefulWidget {
  const RemindersPage({super.key});

  @override
  State<RemindersPage> createState() => _RemindersPageState();
}

class _RemindersPageState extends State<RemindersPage> {
  final store = ReminderStore();
  bool _loading = true;
  BannerAd? _banner;

  @override
  void initState() {
    super.initState();
    _prepare();
  }

  Future<void> _prepare() async {
    await store.load();
    await NotificationService.instance.requestPermissions();
    _loadBannerAd();
    setState(() => _loading = false);
  }

  void _loadBannerAd() {
    final ad = BannerAd(
      size: AdSize.banner,
      adUnitId: 'ca-app-pub-3940256099942544/6300978111', // Test Banner ID
      listener: BannerAdListener(),
      request: const AdRequest(),
    );
    ad.load();
    _banner = ad;
  }

  Future<void> _openEditor([Reminder? r]) async {
    final res = await showDialog<Reminder>(
      context: context,
      builder: (_) => ReminderEditor(existing: r),
    );
    if (res != null) {
      if (r == null) {
        await store.add(res);
      } else {
        await store.update(res);
      }
      // Schedule/Update notification
      await NotificationService.instance.scheduleReminder(res);
      setState(() {});
    }
  }

  @override
  void dispose() {
    _banner?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final items = store.all();
    return Scaffold(
      appBar: AppBar(
        title: const Text('تذكير — Tathkeer'),
        centerTitle: true,
        actions: [
          IconButton(
            icon: const Icon(Icons.privacy_tip_outlined),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const PrivacyPolicyPage()),
            ),
            tooltip: 'سياسة الخصوصية',
          )
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                Expanded(
                  child: items.isEmpty
                      ? const Center(child: Text('لا يوجد تذكيرات بعد. اضغط + لإضافة تذكير.'))
                      : ListView.builder(
                          itemCount: items.length,
                          itemBuilder: (_, i) {
                            final r = items[i];
                            final df = DateFormat('yyyy-MM-dd HH:mm');
                            return Dismissible(
                              key: ValueKey(r.id),
                              background: Container(
                                alignment: Alignment.centerRight,
                                padding: const EdgeInsets.symmetric(horizontal: 16),
                                child: const Icon(Icons.delete),
                              ),
                              direction: DismissDirection.endToStart,
                              onDismissed: (_) async {
                                await store.remove(r.id);
                                await NotificationService.instance.cancel(r.id);
                                setState(() {});
                              },
                              child: ListTile(
                                title: Text(
                                  r.title,
                                  style: TextStyle(
                                    decoration: r.done ? TextDecoration.lineThrough : null,
                                  ),
                                ),
                                subtitle: Text(df.format(r.when)),
                                leading: Checkbox(
                                  value: r.done,
                                  onChanged: (v) async {
                                    await store.toggleDone(r.id, v ?? false);
                                    setState(() {});
                                  },
                                ),
                                onTap: () => _openEditor(r),
                              ),
                            );
                          },
                        ),
                ),
                if (_banner != null)
                  SizedBox(
                    height: _banner!.size.height.toDouble(),
                    width: _banner!.size.width.toDouble(),
                    child: AdWidget(ad: _banner!),
                  ),
              ],
            ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _openEditor(),
        child: const Icon(Icons.add),
      ),
    );
  }
}

class ReminderEditor extends StatefulWidget {
  final Reminder? existing;
  const ReminderEditor({super.key, this.existing});

  @override
  State<ReminderEditor> createState() => _ReminderEditorState();
}

class _ReminderEditorState extends State<ReminderEditor> {
  late TextEditingController _title;
  late DateTime _when;

  @override
  void initState() {
    super.initState();
    _title = TextEditingController(text: widget.existing?.title ?? '');
    _when = widget.existing?.when ?? DateTime.now().add(const Duration(hours: 1));
  }

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  Future<void> _pickDateTime() async {
    final d = await showDatePicker(
      context: context,
      firstDate: DateTime.now().subtract(const Duration(days: 1)),
      lastDate: DateTime.now().add(const Duration(days: 3650)),
      initialDate: _when,
    );
    if (d == null) return;
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_when),
    );
    if (t == null) return;
    setState(() {
      _when = DateTime(d.year, d.month, d.day, t.hour, t.minute);
    });
  }

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.existing != null;
    return AlertDialog(
      title: Text(isEdit ? 'تعديل تذكير' : 'إضافة تذكير'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _title,
            decoration: const InputDecoration(
              labelText: 'نص التذكير',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Text(DateFormat('yyyy-MM-dd HH:mm').format(_when)),
              ),
              TextButton(
                onPressed: _pickDateTime,
                child: const Text('اختيار الوقت'),
              ),
            ],
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('إلغاء'),
        ),
        FilledButton(
          onPressed: () {
            final title = _title.text.trim();
            if (title.isEmpty) return;
            final r = Reminder(
              id: widget.existing?.id ?? UniqueKey().toString(),
              title: title,
              when: _when,
              done: widget.existing?.done ?? false,
            );
            Navigator.pop(context, r);
          },
          child: Text(isEdit ? 'حفظ' : 'إضافة'),
        ),
      ],
    );
  }
}

class NotificationService {
  NotificationService._();
  static final instance = NotificationService._();

  final _plugin = FlutterLocalNotificationsPlugin();

  Future<void> init() async {
    const android = AndroidInitializationSettings('@mipmap/ic_launcher');
    const init = InitializationSettings(android: android);
    await _plugin.initialize(init);
  }

  Future<void> requestPermissions() async {
    final androidImpl = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    await androidImpl?.requestNotificationsPermission();
  }

  Future<void> scheduleReminder(Reminder r) async {
    final whenTz = tz.TZDateTime.from(r.when, tz.local);
    final details = const NotificationDetails(
      android: AndroidNotificationDetails(
        'tathkeer_channel',
        'Reminders',
        channelDescription: 'تذكيرات مجدوَلة',
        importance: Importance.max,
        priority: Priority.high,
      ),
    );
    await _plugin.zonedSchedule(
      r.id.hashCode,
      'تذكير',
      r.title,
      whenTz,
      details,
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      uiLocalNotificationDateInterpretation: UILocalNotificationDateInterpretation.absoluteTime,
      matchDateTimeComponents: null,
      payload: r.id,
    );
  }

  Future<void> cancel(String id) async {
    await _plugin.cancel(id.hashCode);
  }
}

class PrivacyPolicyPage extends StatelessWidget {
  const PrivacyPolicyPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('سياسة الخصوصية')),
      body: const Padding(
        padding: EdgeInsets.all(16),
        child: SingleChildScrollView(
          child: Text(
            'هذه نسخة تجريبية من تطبيق تذكير. لا يقوم التطبيق بجمع بيانات شخصية سوى بيانات الاستخدام الخاصة بإعلانات جوجل (عند التفعيل في الإصدار النهائي). '
            'إذا كنت في أوروبا فقد يتم عرض شاشة موافقة قبل عرض الإعلانات بحسب إعداداتك. '
            'يرجى استبدال هذا النص برابط سياسة خصوصية كاملة على موقعك قبل نشر التطبيق على متجر بلاي.',
            textAlign: TextAlign.start,
          ),
        ),
      ),
    );
  }
}
