import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:image_picker/image_picker.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import 'package:url_launcher/url_launcher.dart';

// ======================= Models =======================
class Product {
  String id, name, category, desc, image;
  double price;
  Product({this.id = '', required this.name, required this.category, this.desc = '', this.image = '', this.price = 0});
  Map<String, dynamic> toDb() => {'name': name, 'category': category, 'price': price, 'descr': desc, 'image': image};
  factory Product.fromDoc(DocumentSnapshot<Map<String, dynamic>> d) {
    final j = d.data() ?? {};
    return Product(id: d.id, name: j['name'] ?? '', category: j['category'] ?? '', desc: j['descr'] ?? '', image: j['image'] ?? '', price: (j['price'] ?? 0).toDouble());
  }
}

class Booking {
  int id, qty;
  String docId, item, category, customer, address, phone, note;
  double price;
  DateTime date;
  bool done;
  Booking({this.id = 0, this.docId = '', required this.item, required this.category, required this.qty, required this.price, required this.customer,
      required this.address, required this.phone, required this.date, this.note = '', this.done = false});
  Map<String, dynamic> toDb() => {'nid': id, 'item': item, 'category': category, 'qty': qty, 'price': price, 'customer': customer,
        'address': address, 'phone': phone, 'date': date.toIso8601String().substring(0, 10), 'note': note, 'done': done};
  factory Booking.fromDoc(DocumentSnapshot<Map<String, dynamic>> d) {
    final j = d.data() ?? {};
    return Booking(id: j['nid'] ?? 0, docId: d.id, item: j['item'] ?? '', category: j['category'] ?? '', qty: j['qty'] ?? 1,
        price: (j['price'] ?? 0).toDouble(), customer: j['customer'] ?? '', address: j['address'] ?? '', phone: j['phone'] ?? '',
        date: DateTime.tryParse(j['date'] ?? '') ?? DateTime.now(), note: j['note'] ?? '', done: j['done'] ?? false);
  }
}

// ======================= Store (Firebase) =======================
FirebaseFirestore get db => FirebaseFirestore.instance;

class Store extends ChangeNotifier {
  List<Product> products = [];
  List<Booking> bookings = [];
  List<String> cats = ['كيك', 'هدايا', 'عصائر', 'مثلجات', 'مكسرات'];
  String shopName = 'كيك وهدايا نور الهدى';
  String whatsapp = '';
  int startDays = 4;
  int h1 = 9, h2 = 18;
  String error = '';

  bool get isOwner {
    final u = FirebaseAuth.instance.currentUser;
    return u != null && !u.isAnonymous;
  }

  Future<void> renameCat(String old, String name) async {
    final batch = db.batch();
    for (final p in products.where((p) => p.category == old)) {
      p.category = name;
      batch.update(db.collection('products').doc(p.id), {'category': name});
    }
    for (final b in bookings.where((b) => b.category == old)) {
      b.category = name;
      batch.update(db.collection('bookings').doc(b.docId), {'category': name});
    }
    await batch.commit();
    cats = cats.map((c) => c == old ? name : c).toList();
    await saveSettings();
  }

  Future<void> load() async {
    try {
      error = '';
      final s = await db.collection('settings').doc('main').get();
      if (s.exists) {
        final j = s.data()!;
        shopName = j['shop_name'] ?? shopName;
        whatsapp = j['whatsapp'] ?? '';
        cats = List<String>.from(j['cats'] ?? cats);
        startDays = j['start_days'] ?? 4;
        h1 = j['h1'] ?? 9;
        h2 = j['h2'] ?? 18;
      }
      final pr = await db.collection('products').get();
      products = pr.docs.map((e) => Product.fromDoc(e)).toList()..sort((a, b) => a.name.compareTo(b.name));
      if (isOwner) {
        final bk = await db.collection('bookings').get();
        bookings = bk.docs.map((e) => Booking.fromDoc(e)).toList();
      } else {
        bookings = [];
      }
    } catch (e) {
      error = 'تعذر الاتصال بالسيرفر، تأكد من الإنترنت';
    }
    notifyListeners();
  }

  Future<void> saveSettings() async {
    await db.collection('settings').doc('main').set({'shop_name': shopName, 'whatsapp': whatsapp, 'cats': cats, 'start_days': startDays, 'h1': h1, 'h2': h2}, SetOptions(merge: true));
    notifyListeners();
  }

  Future<void> saveProduct(Product p) async {
    if (p.id.isEmpty) {
      final r = await db.collection('products').add(p.toDb());
      p.id = r.id;
      products.add(p);
    } else {
      await db.collection('products').doc(p.id).set(p.toDb());
      products[products.indexWhere((x) => x.id == p.id)] = p;
    }
    notifyListeners();
  }

  Future<void> deleteProduct(Product p) async {
    await db.collection('products').doc(p.id).delete();
    products.removeWhere((x) => x.id == p.id);
    notifyListeners();
  }

  Future<void> saveBooking(Booking b) async {
    if (b.docId.isEmpty) {
      b.id = (DateTime.now().millisecondsSinceEpoch ~/ 1000) % 20000000 + 1;
      final r = await db.collection('bookings').add(b.toDb());
      b.docId = r.id;
      bookings.add(b);
    } else {
      await db.collection('bookings').doc(b.docId).set(b.toDb());
      bookings[bookings.indexWhere((x) => x.docId == b.docId)] = b;
    }
    notifyListeners();
  }

  Future<void> deleteBooking(Booking b) async {
    await db.collection('bookings').doc(b.docId).delete();
    bookings.removeWhere((x) => x.docId == b.docId);
    notifyListeners();
  }
}

final store = Store();

// ======================= Helpers =======================
const _days = ['الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت', 'الأحد'];
String fmtDate(DateTime d) => '${_days[d.weekday - 1]}  ${d.year}/${d.month}/${d.day}';
String fmtPrice(double v) {
  final s = v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);
  return s.replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (m) => ',') + ' د.ع';
}

String waNumber(String raw) {
  var n = raw.replaceAll(RegExp(r'[^0-9]'), '');
  if (n.startsWith('00')) n = n.substring(2);
  if (n.startsWith('0')) n = '964${n.substring(1)}';
  return n;
}

Future<void> openWa(String phone, String text) async {
  final uri = Uri.parse('https://wa.me/${waNumber(phone)}?text=${Uri.encodeComponent(text)}');
  await launchUrl(uri, mode: LaunchMode.externalApplication);
}

Future<void> callPhone(String phone) async => launchUrl(Uri.parse('tel:$phone'));

Widget pimg(String path, {double? h}) {
  final ph = Container(
      height: h,
      width: double.infinity,
      color: const Color(0xFFFCE4EC),
      child: const Icon(Icons.cake, size: 48, color: Color(0xFFE91E63)));
  if (path.isNotEmpty) {
    try {
      return Image.memory(base64Decode(path), fit: BoxFit.cover, width: double.infinity, height: h, gaplessPlayback: true, errorBuilder: (_, __, ___) => ph);
    } catch (_) {}
  }
  return ph;
}

String errText(Object e) {
  final t = e.toString().replaceAll('\n', ' ');
  return t.length > 140 ? t.substring(0, 140) : t;
}

IconData catIcon(String c) {
  if (c.contains('كيك') || c.contains('تورت')) return Icons.cake;
  if (c.contains('هدا') || c.contains('هدي')) return Icons.card_giftcard;
  if (c.contains('عصير') || c.contains('مشروب')) return Icons.local_drink;
  if (c.contains('مثلج') || c.contains('آيس') || c.contains('ايس') || c.contains('بوظة')) return Icons.icecream;
  if (c.contains('مكسر')) return Icons.spa;
  return Icons.category;
}

Future<String?> askNewCat(BuildContext context) async {
  final c = TextEditingController();
  final r = await showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
              title: const Text('قسم جديد'),
              content: TextField(controller: c, autofocus: true, decoration: const InputDecoration(hintText: 'مثال: هدايا عيد ميلاد')),
              actions: [
                TextButton(onPressed: () => Navigator.pop(d), child: const Text('إلغاء')),
                TextButton(onPressed: () => Navigator.pop(d, c.text.trim()), child: const Text('إضافة')),
              ]));
  if (r == null || r.isEmpty) return null;
  if (!store.cats.contains(r)) {
    store.cats.add(r);
    try {
      await store.saveSettings();
    } catch (_) {}
  }
  return r;
}

// ======================= Notifications =======================
final fln = FlutterLocalNotificationsPlugin();

Future<void> initNotif() async {
  tzdata.initializeTimeZones();
  tz.setLocalLocation(tz.getLocation('Asia/Baghdad'));
  await fln.initialize(const InitializationSettings(android: AndroidInitializationSettings('@mipmap/ic_launcher')));
  final a = fln.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
  await a?.requestNotificationsPermission();
}

Future<String> scheduleBooking(Booking b) async {
  try {
    await _scheduleRaw(b);
    return '';
  } catch (e) {
    return errText(e);
  }
}

Future<void> _scheduleRaw(Booking b) async {
  for (var k = 0; k < 60; k++) {
    await fln.cancel(b.id * 100 + k);
  }
  if (b.done) return;
  final now = tz.TZDateTime.now(tz.local);
  const details = NotificationDetails(
      android: AndroidNotificationDetails('bookings', 'تذكير الحجوزات',
          importance: Importance.max, priority: Priority.high, playSound: true));
  var k = 0;
  for (var d = store.startDays; d >= 0; d--) {
    final day = b.date.subtract(Duration(days: d));
    for (final h in [store.h1, store.h2]) {
      final t = tz.TZDateTime(tz.local, day.year, day.month, day.day, h);
      if (t.isAfter(now)) {
        String body;
        if (d == 0) {
          body = 'اليوم موعد تسليم حجز ${b.customer}: ${b.qty} × ${b.item}';
        } else if (d <= 2) {
          body = 'باقي $d يوم على حجز ${b.customer} (${b.item}) — اتصل بالزبون لتأكيد الحجز';
        } else {
          body = 'باقي $d أيام على حجز ${b.customer}: ${b.qty} × ${b.item}';
        }
        await fln.zonedSchedule(b.id * 100 + k, 'تذكير حجز', body, t, details,
            androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
            uiLocalNotificationDateInterpretation: UILocalNotificationDateInterpretation.absoluteTime);
      }
      k++;
    }
  }
}

Future<void> cancelBooking(Booking b) async {
  try {
    for (var k = 0; k < 60; k++) {
      await fln.cancel(b.id * 100 + k);
    }
  } catch (_) {}
}

Future<bool> confirm(BuildContext context, String title) async =>
    await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(title: Text(title), actions: [
              TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('لا')),
              TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('نعم')),
            ])) ==
    true;

Future<String?> askText(BuildContext context, String title, [String initial = '']) async {
  var v = initial;
  final r = await showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(title: Text(title), content: TextFormField(initialValue: initial, autofocus: true, onChanged: (x) => v = x), actions: [
            TextButton(onPressed: () => Navigator.pop(d), child: const Text('إلغاء')),
            TextButton(onPressed: () => Navigator.pop(d, v.trim()), child: const Text('حفظ')),
          ]));
  return (r == null || r.isEmpty) ? null : r;
}

Future<void> guard(BuildContext context, Future<void> Function() job) async {
  final m = ScaffoldMessenger.of(context);
  try {
    await job();
  } catch (e) {
    m.showSnackBar(SnackBar(content: Text('فشلت العملية: ${errText(e)}')));
  }
}

Future<void> removeBooking(Booking b) async {
  await store.deleteBooking(b);
  await cancelBooking(b);
}

// ======================= App =======================
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const App());
}

class Boot extends StatefulWidget {
  const Boot({super.key});
  @override
  State<Boot> createState() => _BootState();
}

class _BootState extends State<Boot> {
  bool ready = false;
  String fatal = '';

  @override
  void initState() {
    super.initState();
    start();
  }

  Future<void> start() async {
    setState(() {
      ready = false;
      fatal = '';
    });
    try {
      await Firebase.initializeApp(
          options: const FirebaseOptions(
              apiKey: String.fromEnvironment('FB_API_KEY', defaultValue: 'AIzaSyBGTQhIIvicKltysrn51gYc8NsKOtZaW74'),
              appId: String.fromEnvironment('FB_APP_ID', defaultValue: '1:727289785746:android:602ed485b51a121204254b'),
              messagingSenderId: String.fromEnvironment('FB_SENDER_ID', defaultValue: '727289785746'),
              projectId: String.fromEnvironment('FB_PROJECT_ID', defaultValue: 'cakeshop-17042')));
    } catch (e) {
      if (!e.toString().contains('duplicate-app')) {
        if (mounted) setState(() => fatal = 'تعذر تشغيل Firebase: ${errText(e)}');
        return;
      }
    }
    try {
      await initNotif().timeout(const Duration(seconds: 10));
    } catch (_) {}
    await store.load().timeout(const Duration(seconds: 12), onTimeout: () {
      store.error = 'الاتصال بطيء، اسحب للأسفل لتحديث البيانات';
    });
    if (mounted) setState(() => ready = true);
    if (store.isOwner) {
      for (final b in store.bookings) {
        await scheduleBooking(b);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (ready) return const Home();
    return Scaffold(
        body: Center(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
      const Icon(Icons.cake, size: 64, color: _pink),
      const SizedBox(height: 16),
      if (fatal.isEmpty) const CircularProgressIndicator() else Padding(padding: const EdgeInsets.all(16), child: Text(fatal, textAlign: TextAlign.center)),
      const SizedBox(height: 12),
      if (fatal.isEmpty) const Text('جاري التحميل...') else FilledButton(onPressed: start, child: const Text('إعادة المحاولة')),
    ])));
  }
}

class App extends StatelessWidget {
  const App({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'كيك وهدايا نور الهدى',
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: ThemeData(useMaterial3: true, colorSchemeSeed: const Color(0xFFE91E63)),
      home: const Boot(),
    );
  }
}

class Home extends StatefulWidget {
  const Home({super.key});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  int i = 0;
  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
        listenable: store,
        builder: (context, _) {
          if (!store.isOwner) return const Scaffold(body: SafeArea(child: ShowroomPage()));
          final pages = [const BookingsPage(), const ProductsPage(), const ShowroomPage(), const ChatsPage(), const SettingsPage()];
          return Scaffold(
            body: SafeArea(child: pages[i]),
            bottomNavigationBar: NavigationBar(
              selectedIndex: i,
              onDestinationSelected: (v) => setState(() => i = v),
              destinations: const [
                NavigationDestination(icon: Icon(Icons.event_note), label: 'الحجوزات'),
                NavigationDestination(icon: Icon(Icons.inventory_2), label: 'المنتجات'),
                NavigationDestination(icon: Icon(Icons.storefront), label: 'المعرض'),
                NavigationDestination(icon: ChatsIcon(), label: 'الرسائل'),
                NavigationDestination(icon: Icon(Icons.settings), label: 'الإعدادات'),
              ],
            ),
          );
        });
  }
}

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});
  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final email = TextEditingController(), pass = TextEditingController();
  bool busy = false;
  String err = '';

  Future<void> login() async {
    setState(() {
      busy = true;
      err = '';
    });
    try {
      await FirebaseAuth.instance.signInWithEmailAndPassword(email: email.text.trim(), password: pass.text);
      await store.load();
      for (final b in store.bookings) {
        await scheduleBooking(b);
      }
      if (mounted) Navigator.pop(context);
    } catch (e) {
      setState(() => err = 'البريد أو كلمة المرور غير صحيحة');
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('دخول صاحب المحل')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        TextField(controller: email, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(labelText: 'البريد الإلكتروني', border: OutlineInputBorder())),
        const SizedBox(height: 12),
        TextField(controller: pass, obscureText: true, decoration: const InputDecoration(labelText: 'كلمة المرور', border: OutlineInputBorder())),
        if (err.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text(err, style: const TextStyle(color: Colors.red))),
        const SizedBox(height: 20),
        FilledButton(onPressed: busy ? null : login, child: Text(busy ? '...' : 'دخول')),
      ]),
    );
  }
}

// ======================= Bookings =======================
class BookingsPage extends StatelessWidget {
  const BookingsPage({super.key});
  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final list = [...store.bookings]..sort((a, b) {
            if (a.done != b.done) return a.done ? 1 : -1;
            return a.date.compareTo(b.date);
          });
        return Scaffold(
          appBar: AppBar(title: const Text('الحجوزات'), actions: [
            IconButton(
                tooltip: 'مسح الحجوزات المنتهية',
                icon: const Icon(Icons.delete_sweep),
                onPressed: () async {
                  final n = DateTime.now();
                  final old = store.bookings.where((b) => b.done || b.date.isBefore(DateTime(n.year, n.month, n.day))).toList();
                  if (old.isEmpty) return;
                  if (await confirm(context, 'مسح ${old.length} حجز (المسلّمة والفائت موعدها)؟') && context.mounted) {
                    await guard(context, () async {
                      for (final b in old) {
                        await removeBooking(b);
                      }
                    });
                  }
                }),
          ]),
          floatingActionButton: FloatingActionButton.extended(
              icon: const Icon(Icons.add),
              label: const Text('حجز جديد'),
              onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const BookingForm()))),
          body: list.isEmpty
              ? const Center(child: Text('لا توجد حجوزات'))
              : RefreshIndicator(
                  onRefresh: store.load,
                  child: ListView.builder(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(8, 8, 8, 90),
                      itemCount: list.length,
                      itemBuilder: (c, idx) => _card(c, list[idx]))),
        );
      },
    );
  }

  Widget _card(BuildContext context, Booking b) {
    final today = DateTime.now();
    final diff = DateTime(b.date.year, b.date.month, b.date.day).difference(DateTime(today.year, today.month, today.day)).inDays;
    final urgent = !b.done && diff <= 1;
    return Card(
      color: b.done ? Colors.grey.shade200 : (urgent ? const Color(0xFFFFF3E0) : null),
      child: InkWell(
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => BookingForm(booking: b))),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(b.customer, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold))),
              Chip(label: Text(b.done ? 'تم التسليم' : (diff < 0 ? 'متأخر' : (diff == 0 ? 'اليوم' : 'باقي $diff يوم')))),
            ]),
            Text('${b.category.isEmpty ? '' : '${b.category} — '}${b.qty} × ${b.item}'),
            Text('السعر: ${fmtPrice(b.price)}  |  المجموع: ${fmtPrice(b.price * b.qty)}'),
            Text('الموعد: ${fmtDate(b.date)}'),
            if (b.address.isNotEmpty) Text('العنوان: ${b.address}'),
            if (b.phone.isNotEmpty) Text('الهاتف: ${b.phone}'),
            if (b.note.isNotEmpty) Text('ملاحظة: ${b.note}'),
            Row(children: [
              if (b.phone.isNotEmpty) ...[
                IconButton(
                    tooltip: 'واتساب',
                    icon: const Icon(Icons.chat, color: Color(0xFF25D366)),
                    onPressed: () => openWa(b.phone, 'السلام عليكم ${b.customer}، بخصوص حجزك (${b.qty} × ${b.item}) يوم ${fmtDate(b.date)}')),
                IconButton(tooltip: 'اتصال', icon: const Icon(Icons.call, color: Colors.blue), onPressed: () => callPhone(b.phone)),
              ],
              const Spacer(),
              IconButton(
                  tooltip: b.done ? 'إلغاء التسليم' : 'تم التسليم',
                  icon: Icon(b.done ? Icons.undo : Icons.check_circle, color: Colors.green),
                  onPressed: () async {
                    b.done = !b.done;
                    await store.saveBooking(b);
                    await scheduleBooking(b);
                  }),
              IconButton(
                  tooltip: 'حذف',
                  icon: const Icon(Icons.delete, color: Colors.red),
                  onPressed: () async {
                    if (await confirm(context, 'حذف الحجز؟') && context.mounted) {
                      await guard(context, () => removeBooking(b));
                    }
                  }),
            ])
          ]),
        ),
      ),
    );
  }
}

class BookingForm extends StatefulWidget {
  final Booking? booking;
  const BookingForm({super.key, this.booking});
  @override
  State<BookingForm> createState() => _BookingFormState();
}

class _BookingFormState extends State<BookingForm> {
  final item = TextEditingController(), qty = TextEditingController(text: '1'), price = TextEditingController();
  final customer = TextEditingController(), address = TextEditingController(), phone = TextEditingController(), note = TextEditingController();
  String category = '';
  DateTime date = DateTime.now().add(const Duration(days: 1));

  @override
  void initState() {
    super.initState();
    category = store.cats.isNotEmpty ? store.cats.first : '';
    final b = widget.booking;
    if (b != null) {
      item.text = b.item;
      qty.text = '${b.qty}';
      price.text = b.price.toStringAsFixed(b.price == b.price.roundToDouble() ? 0 : 2);
      customer.text = b.customer;
      address.text = b.address;
      phone.text = b.phone;
      note.text = b.note;
      category = b.category;
      date = b.date;
    }
  }

  void pickProduct() {
    showModalBottomSheet(
        context: context,
        builder: (c) => ListView(
            children: store.products
                .map((p) => ListTile(
                    title: Text(p.name),
                    subtitle: Text('${p.category} — ${fmtPrice(p.price)}'),
                    onTap: () {
                      setState(() {
                        item.text = p.name;
                        price.text = p.price.toStringAsFixed(p.price == p.price.roundToDouble() ? 0 : 2);
                        category = p.category;
                      });
                      Navigator.pop(c);
                    }))
                .toList()));
  }

  Future<void> save() async {
    if (item.text.trim().isEmpty || customer.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('اكتب المادة واسم الزبون')));
      return;
    }
    final old = widget.booking;
    final b = Booking(
        id: old?.id ?? 0,
        item: item.text.trim(),
        category: category,
        qty: int.tryParse(qty.text) ?? 1,
        price: double.tryParse(price.text) ?? 0,
        customer: customer.text.trim(),
        address: address.text.trim(),
        phone: phone.text.trim(),
        date: date,
        note: note.text.trim(),
        done: old?.done ?? false);
    try {
      await store.saveBooking(b);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('فشل الحفظ: ${errText(e)}')));
      return;
    }
    final err = await scheduleBooking(b);
    if (err.isNotEmpty && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('تم حفظ الحجز، لكن فشل ضبط التذكير: $err')));
    }
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final cats = {...store.cats, if (category.isNotEmpty) category}.toList();
    return Scaffold(
      appBar: AppBar(title: Text(widget.booking == null ? 'حجز جديد' : 'تعديل الحجز'), actions: [
        if (widget.booking != null)
          IconButton(
              icon: const Icon(Icons.delete),
              onPressed: () async {
                if (await confirm(context, 'حذف الحجز؟') && context.mounted) {
                  await guard(context, () async {
                    await removeBooking(widget.booking!);
                    if (context.mounted) Navigator.pop(context);
                  });
                }
              }),
      ]),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Row(children: [
          Expanded(child: TextField(controller: item, decoration: const InputDecoration(labelText: 'المادة المحجوزة', border: OutlineInputBorder()))),
          IconButton(icon: const Icon(Icons.list_alt), tooltip: 'من المنتجات', onPressed: store.products.isEmpty ? null : pickProduct),
        ]),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
            value: cats.contains(category) ? category : null,
            decoration: const InputDecoration(labelText: 'القسم', border: OutlineInputBorder()),
            items: cats.map((e) => DropdownMenuItem(value: e, child: Text(e))).toList(),
            onChanged: (v) => setState(() => category = v ?? '')),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(child: TextField(controller: qty, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'العدد', border: OutlineInputBorder()))),
          const SizedBox(width: 12),
          Expanded(child: TextField(controller: price, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'سعر الواحدة', border: OutlineInputBorder()))),
        ]),
        const SizedBox(height: 12),
        TextField(controller: customer, decoration: const InputDecoration(labelText: 'اسم الزبون', border: OutlineInputBorder())),
        const SizedBox(height: 12),
        TextField(controller: address, decoration: const InputDecoration(labelText: 'العنوان', border: OutlineInputBorder())),
        const SizedBox(height: 12),
        TextField(controller: phone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'رقم الهاتف (واتساب)', border: OutlineInputBorder())),
        const SizedBox(height: 12),
        OutlinedButton.icon(
            icon: const Icon(Icons.calendar_month),
            label: Text('موعد الحجز: ${fmtDate(date)}'),
            onPressed: () async {
              final d = await showDatePicker(context: context, initialDate: date, firstDate: date.isBefore(DateTime.now()) ? date.subtract(const Duration(days: 1)) : DateTime.now().subtract(const Duration(days: 1)), lastDate: DateTime.now().add(const Duration(days: 730)));
              if (d != null) setState(() => date = d);
            }),
        const SizedBox(height: 12),
        TextField(controller: note, maxLines: 2, decoration: const InputDecoration(labelText: 'ملاحظات', border: OutlineInputBorder())),
        const SizedBox(height: 20),
        FilledButton.icon(icon: const Icon(Icons.save), label: const Text('حفظ'), onPressed: save),
      ]),
    );
  }
}

// ======================= Products =======================
class ProductsPage extends StatelessWidget {
  const ProductsPage({super.key});
  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
        listenable: store,
        builder: (context, _) => Scaffold(
              appBar: AppBar(title: const Text('المنتجات')),
              floatingActionButton: FloatingActionButton.extended(
                  icon: const Icon(Icons.add),
                  label: const Text('منتج جديد'),
                  onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ProductForm()))),
              body: store.products.isEmpty
                  ? const Center(child: Text('أضف منتجات محلك'))
                  : ListView.builder(
                      padding: const EdgeInsets.only(bottom: 90),
                      itemCount: store.products.length,
                      itemBuilder: (c, i) {
                        final p = store.products[i];
                        return ListTile(
                          leading: SizedBox(width: 56, height: 56, child: ClipRRect(borderRadius: BorderRadius.circular(8), child: pimg(p.image, h: 56))),
                          title: Text(p.name),
                          subtitle: Text('${p.category} — ${fmtPrice(p.price)}'),
                          onTap: () => Navigator.push(c, MaterialPageRoute(builder: (_) => ProductForm(product: p))),
                          trailing: IconButton(
                              icon: const Icon(Icons.delete, color: Colors.red),
                              onPressed: () async {
                                if (await confirm(c, 'حذف ${p.name}؟') && c.mounted) await guard(c, () => store.deleteProduct(p));
                              }),
                        );
                      }),
            ));
  }
}

class ProductForm extends StatefulWidget {
  final Product? product;
  final String? cat;
  const ProductForm({super.key, this.product, this.cat});
  @override
  State<ProductForm> createState() => _ProductFormState();
}

class _ProductFormState extends State<ProductForm> {
  final name = TextEditingController(), price = TextEditingController(), desc = TextEditingController();
  String category = '', image = '';

  @override
  void initState() {
    super.initState();
    category = store.cats.isNotEmpty ? store.cats.first : '';
    if (widget.cat != null && widget.cat!.isNotEmpty) category = widget.cat!;
    final p = widget.product;
    if (p != null) {
      name.text = p.name;
      price.text = p.price.toStringAsFixed(p.price == p.price.roundToDouble() ? 0 : 2);
      desc.text = p.desc;
      category = p.category;
      image = p.image;
    }
  }

  bool uploading = false;

  Future<void> pick() async {
    final x = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 500, imageQuality: 60);
    if (x == null) return;
    setState(() => uploading = true);
    try {
      final bytes = await x.readAsBytes();
      setState(() => image = base64Encode(bytes));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('فشل قراءة الصورة')));
    }
    if (mounted) setState(() => uploading = false);
  }

  Future<void> save() async {
    if (name.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('اكتب اسم المنتج أولاً')));
      return;
    }
    final old = widget.product;
    final p = Product(
        id: old?.id ?? '',
        name: name.text.trim(),
        category: category,
        price: double.tryParse(price.text) ?? 0,
        desc: desc.text.trim(),
        image: image);
    try {
      await store.saveProduct(p);
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('فشل الحفظ: ${errText(e)}')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final cats = {...store.cats, if (category.isNotEmpty) category}.toList();
    return Scaffold(
      appBar: AppBar(title: Text(widget.product == null ? 'منتج جديد' : 'تعديل المنتج'), actions: [
        if (widget.product != null)
          IconButton(
              icon: const Icon(Icons.delete),
              onPressed: () async {
                if (await confirm(context, 'حذف المنتج؟') && context.mounted) {
                  await guard(context, () async {
                    await store.deleteProduct(widget.product!);
                    if (context.mounted) Navigator.pop(context);
                  });
                }
              }),
      ]),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        GestureDetector(onTap: pick, child: ClipRRect(borderRadius: BorderRadius.circular(12), child: pimg(image, h: 180))),
        if (image.isNotEmpty) TextButton.icon(onPressed: () => setState(() => image = ''), icon: const Icon(Icons.delete), label: const Text('حذف الصورة')),
        TextButton.icon(onPressed: uploading ? null : pick, icon: const Icon(Icons.photo), label: Text(uploading ? 'جاري المعالجة...' : 'اختيار صورة')),
        TextField(controller: name, decoration: const InputDecoration(labelText: 'اسم المنتج', border: OutlineInputBorder())),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
            value: cats.contains(category) ? category : null,
            decoration: const InputDecoration(labelText: 'القسم', border: OutlineInputBorder()),
            items: [
              ...cats.map((e) => DropdownMenuItem(value: e, child: Text(e))),
              const DropdownMenuItem(value: '__new__', child: Text('＋ قسم جديد...')),
            ],
            onChanged: (v) async {
              if (v == '__new__') {
                final n = await askNewCat(context);
                if (n != null) setState(() => category = n);
              } else {
                setState(() => category = v ?? '');
              }
            }),
        const SizedBox(height: 12),
        TextField(controller: price, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'السعر', border: OutlineInputBorder())),
        const SizedBox(height: 12),
        TextField(controller: desc, maxLines: 3, decoration: const InputDecoration(labelText: 'الوصف', border: OutlineInputBorder())),
        const SizedBox(height: 20),
        FilledButton.icon(icon: const Icon(Icons.save), label: const Text('حفظ'), onPressed: save),
      ]),
    );
  }
}

// ======================= Showroom (customer view) =======================
const _pink = Color(0xFFE91E63);

Widget productCard(BuildContext context, Product p, VoidCallback onTap, {double? w}) {
  return SizedBox(
      width: w,
      child: GestureDetector(
          onTap: onTap,
          child: Card(
              clipBehavior: Clip.antiAlias,
              elevation: 2,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                    child: Stack(fit: StackFit.expand, children: [
                  pimg(p.image),
                  Positioned(
                      left: 8,
                      bottom: 8,
                      child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(color: _pink, borderRadius: BorderRadius.circular(20)),
                          child: Text(fmtPrice(p.price), style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold)))),
                  if (store.isOwner)
                    Positioned(
                        right: 4,
                        top: 4,
                        child: CircleAvatar(
                            radius: 16,
                            backgroundColor: Colors.white,
                            child: IconButton(
                                padding: EdgeInsets.zero,
                                iconSize: 16,
                                icon: const Icon(Icons.edit, color: _pink),
                                onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ProductForm(product: p)))))),
                ])),
                Padding(
                    padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
                    child: Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15))),
              ]))));
}

class ShowroomPage extends StatefulWidget {
  const ShowroomPage({super.key});
  @override
  State<ShowroomPage> createState() => _ShowroomPageState();
}

class _ShowroomPageState extends State<ShowroomPage> {
  String cat = '';
  String q = '';

  void detail(Product p) {
    var n = 1;
    showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        builder: (c) => StatefulBuilder(
            builder: (c, set) => Padding(
                padding: const EdgeInsets.all(16),
                child: SingleChildScrollView(
                    child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  ClipRRect(borderRadius: BorderRadius.circular(16), child: pimg(p.image, h: 240)),
                  const SizedBox(height: 12),
                  Text(p.name, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
                  if (p.category.isNotEmpty)
                    Padding(padding: const EdgeInsets.only(top: 6), child: Chip(avatar: Icon(catIcon(p.category), size: 18), label: Text(p.category))),
                  Text(fmtPrice(p.price), style: const TextStyle(fontSize: 18, color: _pink, fontWeight: FontWeight.bold)),
                  if (p.desc.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text(p.desc)),
                  const SizedBox(height: 8),
                  Row(children: [
                    const Text('العدد:'),
                    IconButton(icon: const Icon(Icons.remove_circle_outline), onPressed: n > 1 ? () => set(() => n--) : null),
                    Text('$n', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                    IconButton(icon: const Icon(Icons.add_circle_outline), onPressed: () => set(() => n++)),
                    const Spacer(),
                    Text('المجموع: ${fmtPrice(p.price * n)}', style: const TextStyle(fontWeight: FontWeight.bold)),
                  ]),
                  const SizedBox(height: 8),
                  SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                          style: FilledButton.styleFrom(backgroundColor: const Color(0xFF25D366), padding: const EdgeInsets.symmetric(vertical: 14)),
                          icon: const Icon(Icons.chat),
                          label: const Text('اطلب عبر واتساب'),
                          onPressed: store.whatsapp.isEmpty ? null : () => openWa(store.whatsapp, 'السلام عليكم، أريد حجز: $n × ${p.name}'))),
                  if (store.isOwner)
                    Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: SizedBox(
                            width: double.infinity,
                            child: OutlinedButton.icon(
                                icon: const Icon(Icons.edit),
                                label: const Text('تعديل المادة'),
                                onPressed: () {
                                  Navigator.pop(c);
                                  Navigator.push(context, MaterialPageRoute(builder: (_) => ProductForm(product: p)));
                                }))),
                ])))));
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
        listenable: store,
        builder: (context, _) {
          final searching = q.isNotEmpty;
          final items = store.products.where((p) => (cat.isEmpty || p.category == cat) && p.name.contains(q)).toList();
          final allCats = [...store.cats, ...store.products.map((p) => p.category).where((c) => c.isNotEmpty && !store.cats.contains(c))].toSet().toList();

          Widget content;
          if (store.products.isEmpty) {
            content = ListView(physics: const AlwaysScrollableScrollPhysics(), children: const [
              SizedBox(height: 120),
              Center(child: Icon(Icons.storefront, size: 64, color: Colors.black26)),
              SizedBox(height: 8),
              Center(child: Text('لا توجد منتجات بعد')),
            ]);
          } else if (cat.isEmpty && !searching) {
            final sections = <Widget>[];
            for (final c in allCats) {
              final list = store.products.where((p) => p.category == c).toList();
              if (list.isEmpty) continue;
              sections.add(Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 8, 4),
                  child: Row(children: [
                    Icon(catIcon(c), color: _pink),
                    const SizedBox(width: 8),
                    Text(c, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                    const Spacer(),
                    TextButton(onPressed: () => setState(() => cat = c), child: const Text('عرض الكل')),
                  ])));
              sections.add(SizedBox(
                  height: 210,
                  child: ListView.builder(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      itemCount: list.length,
                      itemBuilder: (c2, i) => Padding(padding: const EdgeInsets.symmetric(horizontal: 4), child: productCard(context, list[i], () => detail(list[i]), w: 150)))));
            }
            sections.add(const SizedBox(height: 90));
            content = ListView(physics: const AlwaysScrollableScrollPhysics(), children: sections);
          } else if (items.isEmpty) {
            content = ListView(physics: const AlwaysScrollableScrollPhysics(), children: const [SizedBox(height: 120), Center(child: Text('لا توجد منتجات'))]);
          } else {
            content = GridView.builder(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 90),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 2, childAspectRatio: 0.78, crossAxisSpacing: 10, mainAxisSpacing: 10),
                itemCount: items.length,
                itemBuilder: (c, i) => productCard(context, items[i], () => detail(items[i])));
          }

          return Scaffold(
            floatingActionButton: store.isOwner
                ? FloatingActionButton.extended(
                    icon: const Icon(Icons.add),
                    label: const Text('إضافة مادة'),
                    onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ProductForm(cat: cat))))
                : null,
            body: Column(children: [
              Container(
                  width: double.infinity,
                  padding: const EdgeInsets.fromLTRB(16, 18, 8, 18),
                  decoration: const BoxDecoration(
                      gradient: LinearGradient(colors: [Color(0xFFE91E63), Color(0xFFFF7043)]),
                      borderRadius: BorderRadius.vertical(bottom: Radius.circular(24))),
                  child: Row(children: [
                    Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(store.shopName, style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 4),
                      Text(store.cats.take(5).join(' • '), style: const TextStyle(color: Colors.white70)),
                    ])),
                    if (store.whatsapp.isNotEmpty)
                      IconButton(tooltip: 'تواصل معنا', icon: const Icon(Icons.chat, color: Colors.white), onPressed: () => openWa(store.whatsapp, 'السلام عليكم')),
                    if (!store.isOwner)
                      IconButton(
                          tooltip: 'راسلنا من التطبيق',
                          icon: const Icon(Icons.forum, color: Colors.white),
                          onPressed: () => guard(context, () => openMyChat(context))),
                    if (!store.isOwner)
                      IconButton(
                          tooltip: 'دخول صاحب المحل',
                          icon: const Icon(Icons.lock_outline, color: Colors.white),
                          onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const LoginPage()))),
                  ])),
              if (store.error.isNotEmpty) Container(width: double.infinity, color: Colors.amber.shade100, padding: const EdgeInsets.all(8), child: Text(store.error)),
              Padding(
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
                  child: TextField(
                      onChanged: (v) => setState(() => q = v),
                      decoration: InputDecoration(
                          prefixIcon: const Icon(Icons.search),
                          hintText: 'ابحث عن منتج...',
                          filled: true,
                          contentPadding: EdgeInsets.zero,
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(30), borderSide: BorderSide.none)))),
              SizedBox(
                  height: 50,
                  child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 8), children: [
                    for (final c in ['', ...store.cats])
                      Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                          child: ChoiceChip(
                              avatar: Icon(c.isEmpty ? Icons.apps : catIcon(c), size: 18),
                              label: Text(c.isEmpty ? 'الكل' : c),
                              selected: cat == c,
                              onSelected: (_) => setState(() => cat = c))),
                  ])),
              Expanded(child: RefreshIndicator(onRefresh: store.load, child: content)),
            ]),
          );
        });
  }
}

// ======================= Settings =======================
class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late final shop = TextEditingController(text: store.shopName);
  late final wa = TextEditingController(text: store.whatsapp);
  final newCat = TextEditingController();
  late List<String> cats = [...store.cats];
  late int days = store.startDays;
  late int h1 = store.h1;
  late int h2 = store.h2;

  Widget hourBox(String label, int v, void Function(int) on) {
    return Expanded(
        child: DropdownButtonFormField<int>(
            value: v,
            decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
            items: [for (var i = 0; i < 24; i++) DropdownMenuItem(value: i, child: Text('$i:00'))],
            onChanged: (x) => setState(() => on(x ?? v))));
  }

  void addCat() {
    final t = newCat.text.trim();
    if (t.isEmpty || cats.contains(t)) return;
    setState(() {
      cats.add(t);
      newCat.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('الإعدادات')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        TextField(controller: shop, decoration: const InputDecoration(labelText: 'اسم المحل', border: OutlineInputBorder())),
        const SizedBox(height: 12),
        TextField(controller: wa, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'رقم واتساب المحل (لطلبات الزبائن)', border: OutlineInputBorder())),
        const SizedBox(height: 20),
        const Text('الأقسام', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 4, children: [
          for (final c in cats) InputChip(avatar: Icon(catIcon(c), size: 18), label: Text(c), tooltip: 'اضغط للتعديل', onPressed: () async {
            final n = await askText(context, 'تعديل القسم', c);
            if (n == null || cats.contains(n) || !context.mounted) return;
            await guard(context, () async {
              if (store.cats.contains(c)) await store.renameCat(c, n);
              setState(() => cats[cats.indexOf(c)] = n);
            });
          }, onDeleted: () => setState(() => cats.remove(c))),
        ]),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(child: TextField(controller: newCat, onSubmitted: (_) => addCat(), decoration: const InputDecoration(hintText: 'قسم جديد (مثال: هدايا عيد ميلاد)', border: OutlineInputBorder()))),
          const SizedBox(width: 8),
          IconButton.filled(onPressed: addCat, icon: const Icon(Icons.add)),
        ]),
        const SizedBox(height: 20),
        const Text('التذكيرات', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        DropdownButtonFormField<int>(
            value: days,
            decoration: const InputDecoration(labelText: 'يبدأ التذكير قبل الموعد بـ (أيام)', border: OutlineInputBorder()),
            items: [for (var i = 1; i <= 14; i++) DropdownMenuItem(value: i, child: Text('$i'))],
            onChanged: (v) => setState(() => days = v ?? 4)),
        const SizedBox(height: 12),
        Row(children: [
          hourBox('التذكير الأول', h1, (x) => h1 = x),
          const SizedBox(width: 12),
          hourBox('التذكير الثاني', h2, (x) => h2 = x),
        ]),
        const SizedBox(height: 8),
        OutlinedButton.icon(
            icon: const Icon(Icons.notifications_active),
            label: const Text('تجربة التنبيه الآن'),
            onPressed: () => fln.show(
                0,
                'تجربة التنبيه',
                'التنبيهات تشتغل بشكل صحيح',
                const NotificationDetails(android: AndroidNotificationDetails('bookings', 'تذكير الحجوزات', importance: Importance.max, priority: Priority.high)))),
        const SizedBox(height: 20),
        FilledButton.icon(
            icon: const Icon(Icons.save),
            label: const Text('حفظ'),
            onPressed: () async {
              store.shopName = shop.text.trim().isEmpty ? store.shopName : shop.text.trim();
              store.whatsapp = wa.text.trim();
              store.cats = cats;
              store.startDays = days;
              store.h1 = h1;
              store.h2 = h2;
              try {
                await store.saveSettings();
                for (final b in store.bookings) {
                  await scheduleBooking(b);
                }
                if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تم الحفظ')));
              } catch (e) {
                if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('فشل الحفظ: ${errText(e)}')));
              }
            }),
        const SizedBox(height: 12),
        OutlinedButton.icon(
            icon: const Icon(Icons.logout),
            label: const Text('تسجيل الخروج'),
            onPressed: () async {
              for (final b in store.bookings) {
                await cancelBooking(b);
              }
              await FirebaseAuth.instance.signOut();
              await store.load();
            }),
      ]),
    );
  }
}

// ======================= Chat =======================
CollectionReference<Map<String, dynamic>> get chats => db.collection('chats');

Future<void> openMyChat(BuildContext context) async {
  final auth = FirebaseAuth.instance;
  final user = auth.currentUser ?? (await auth.signInAnonymously()).user!;
  final doc = chats.doc(user.uid);
  var name = (await doc.get()).data()?['name'] as String?;
  if (name == null) {
    if (!context.mounted) return;
    name = await askText(context, 'اكتب اسمك');
    if (name == null) return;
    await doc.set({'name': name, 'at': FieldValue.serverTimestamp(), 'unread': false});
  }
  if (!context.mounted) return;
  Navigator.push(context, MaterialPageRoute(builder: (_) => ChatPage(id: user.uid, title: store.shopName)));
}

class ChatsIcon extends StatelessWidget {
  const ChatsIcon({super.key});
  @override
  Widget build(BuildContext context) => StreamBuilder(
      stream: chats.where('unread', isEqualTo: true).snapshots(),
      builder: (c, s) {
        final n = s.data?.docs.length ?? 0;
        return Badge(isLabelVisible: n > 0, label: Text('$n'), child: const Icon(Icons.forum));
      });
}

class ChatsPage extends StatelessWidget {
  const ChatsPage({super.key});

  Future<void> remove(String id) async {
    while (true) {
      final m = await chats.doc(id).collection('msgs').limit(400).get();
      if (m.docs.isEmpty) break;
      final batch = db.batch();
      for (final d in m.docs) {
        batch.delete(d.reference);
      }
      await batch.commit();
    }
    await chats.doc(id).delete();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: const Text('رسائل الزبائن')),
      body: StreamBuilder(
          stream: chats.orderBy('at', descending: true).snapshots(),
          builder: (context, s) {
            if (s.hasError) return Center(child: Text(errText(s.error!)));
            if (!s.hasData) return const Center(child: CircularProgressIndicator());
            if (s.data!.docs.isEmpty) return const Center(child: Text('لا توجد رسائل'));
            return ListView(children: [
              for (final d in s.data!.docs)
                ListTile(
                    leading: Icon(d.data()['unread'] == true ? Icons.mark_chat_unread : Icons.chat_bubble_outline),
                    title: Text(d.data()['name'] ?? 'زبون'),
                    onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ChatPage(id: d.id, title: d.data()['name'] ?? 'زبون'))),
                    trailing: IconButton(
                        icon: const Icon(Icons.delete, color: Colors.red),
                        onPressed: () async {
                          if (await confirm(context, 'حذف المحادثة؟') && context.mounted) await guard(context, () => remove(d.id));
                        })),
            ]);
          }));
}

class ChatPage extends StatefulWidget {
  final String id, title;
  const ChatPage({super.key, required this.id, required this.title});
  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  final text = TextEditingController();
  final owner = store.isOwner;
  late final msgs = chats.doc(widget.id).collection('msgs');
  late final stream = msgs.orderBy('at', descending: true).snapshots();

  void read() {
    if (owner) chats.doc(widget.id).update({'unread': false}).catchError((_) {});
  }

  @override
  void initState() {
    super.initState();
    read();
  }

  Future<void> send() async {
    final t = text.text.trim();
    if (t.isEmpty) return;
    text.clear();
    await guard(context, () async {
      await msgs.add({'text': t, 'fromOwner': owner, 'at': FieldValue.serverTimestamp()});
      await chats.doc(widget.id).set({'at': FieldValue.serverTimestamp(), 'unread': !owner}, SetOptions(merge: true));
    });
  }

  void menu(QueryDocumentSnapshot<Map<String, dynamic>> d, bool mine) {
    showModalBottomSheet(
        context: context,
        builder: (c) => SafeArea(
                child: Wrap(children: [
              if (mine)
                ListTile(
                    leading: const Icon(Icons.edit),
                    title: const Text('تعديل'),
                    onTap: () async {
                      Navigator.pop(c);
                      final n = await askText(context, 'تعديل الرسالة', d.data()['text']);
                      if (n != null && mounted) await guard(context, () => d.reference.update({'text': n}));
                    }),
              ListTile(
                  leading: const Icon(Icons.delete),
                  title: const Text('حذف'),
                  onTap: () {
                    Navigator.pop(c);
                    guard(context, () => d.reference.delete());
                  }),
            ])));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: SafeArea(
          child: Column(children: [
        Expanded(
            child: StreamBuilder(
                stream: stream,
                builder: (context, s) {
                  if (s.hasError) return Center(child: Text(errText(s.error!)));
                  final docs = s.data?.docs ?? [];
                  return ListView(reverse: true, padding: const EdgeInsets.all(8), children: [
                    for (final d in docs)
                      Align(
                          alignment: (d.data()['fromOwner'] == true) == owner ? AlignmentDirectional.centerStart : AlignmentDirectional.centerEnd,
                          child: GestureDetector(
                              onLongPress: () {
                                final mine = (d.data()['fromOwner'] == true) == owner;
                                if (mine || owner) menu(d, mine);
                              },
                              child: Card(
                                  color: (d.data()['fromOwner'] == true) == owner ? const Color(0xFFFCE4EC) : null,
                                  child: Padding(padding: const EdgeInsets.all(12), child: Text(d.data()['text'] ?? ''))))),
                  ]);
                })),
        Padding(
            padding: const EdgeInsets.all(8),
            child: Row(children: [
              Expanded(child: TextField(controller: text, maxLength: 1000, minLines: 1, maxLines: 4, decoration: const InputDecoration(hintText: 'اكتب رسالتك...', counterText: '', border: OutlineInputBorder()))),
              IconButton(icon: const Icon(Icons.send), onPressed: send),
            ])),
      ])));

  @override
  void dispose() {
    read();
    text.dispose();
    super.dispose();
  }
}
