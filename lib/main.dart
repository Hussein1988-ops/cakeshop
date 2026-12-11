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
        date: DateTime.parse(j['date']), note: j['note'] ?? '', done: j['done'] ?? false);
  }
}

// ======================= Store (Firebase) =======================
FirebaseFirestore get db => FirebaseFirestore.instance;

class Store extends ChangeNotifier {
  List<Product> products = [];
  List<Booking> bookings = [];
  List<String> cats = ['كيك', 'هدايا'];
  String shopName = 'محل الكيك والهدايا';
  String whatsapp = '';
  int startDays = 4;
  String error = '';

  bool get isOwner => FirebaseAuth.instance.currentUser != null;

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
    await db.collection('settings').doc('main').set({'shop_name': shopName, 'whatsapp': whatsapp, 'cats': cats, 'start_days': startDays}, SetOptions(merge: true));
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

// ======================= Notifications =======================
final fln = FlutterLocalNotificationsPlugin();

Future<void> initNotif() async {
  tzdata.initializeTimeZones();
  tz.setLocalLocation(tz.getLocation('Asia/Baghdad'));
  await fln.initialize(const InitializationSettings(android: AndroidInitializationSettings('@mipmap/ic_launcher')));
  final a = fln.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
  await a?.requestNotificationsPermission();
}

Future<void> scheduleBooking(Booking b) async {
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
    for (final h in [9, 18]) {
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
  for (var k = 0; k < 60; k++) {
    await fln.cancel(b.id * 100 + k);
  }
}

// ======================= App =======================
void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(
      options: const FirebaseOptions(
          apiKey: String.fromEnvironment('FB_API_KEY', defaultValue: 'AIzaSyBGTQhIIvicKltysrn51gYc8NsKOtZaW74'),
          appId: String.fromEnvironment('FB_APP_ID', defaultValue: '1:727289785746:android:602ed485b51a121204254b'),
          messagingSenderId: String.fromEnvironment('FB_SENDER_ID', defaultValue: '727289785746'),
          projectId: String.fromEnvironment('FB_PROJECT_ID', defaultValue: 'cakeshop-17042')));
  await initNotif();
  await store.load();
  if (store.isOwner) {
    for (final b in store.bookings) {
      await scheduleBooking(b);
    }
  }
  runApp(const App());
}

class App extends StatelessWidget {
  const App({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'محل الكيك والهدايا',
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: ThemeData(useMaterial3: true, colorSchemeSeed: const Color(0xFFE91E63)),
      home: const Home(),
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
          final pages = [const BookingsPage(), const ProductsPage(), const ShowroomPage(), const SettingsPage()];
          return Scaffold(
            body: SafeArea(child: pages[i]),
            bottomNavigationBar: NavigationBar(
              selectedIndex: i,
              onDestinationSelected: (v) => setState(() => i = v),
              destinations: const [
                NavigationDestination(icon: Icon(Icons.event_note), label: 'الحجوزات'),
                NavigationDestination(icon: Icon(Icons.inventory_2), label: 'المنتجات'),
                NavigationDestination(icon: Icon(Icons.storefront), label: 'المعرض'),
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
          appBar: AppBar(title: const Text('الحجوزات')),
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
                    final ok = await showDialog<bool>(
                        context: context,
                        builder: (c) => AlertDialog(title: const Text('حذف الحجز؟'), actions: [
                              TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('لا')),
                              TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('نعم')),
                            ]));
                    if (ok == true) {
                      await cancelBooking(b);
                      await store.deleteBooking(b);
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
      await scheduleBooking(b);
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('فشل الحفظ، تأكد من الإنترنت')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final cats = {...store.cats, if (category.isNotEmpty) category}.toList();
    return Scaffold(
      appBar: AppBar(title: Text(widget.booking == null ? 'حجز جديد' : 'تعديل الحجز')),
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
              final d = await showDatePicker(context: context, initialDate: date, firstDate: DateTime.now().subtract(const Duration(days: 1)), lastDate: DateTime.now().add(const Duration(days: 730)));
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
                              onPressed: () => store.deleteProduct(p)),
                        );
                      }),
            ));
  }
}

class ProductForm extends StatefulWidget {
  final Product? product;
  const ProductForm({super.key, this.product});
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
    if (name.text.trim().isEmpty) return;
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
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('فشل الحفظ، تأكد من الإنترنت')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final cats = {...store.cats, if (category.isNotEmpty) category}.toList();
    return Scaffold(
      appBar: AppBar(title: Text(widget.product == null ? 'منتج جديد' : 'تعديل المنتج')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        GestureDetector(onTap: pick, child: ClipRRect(borderRadius: BorderRadius.circular(12), child: pimg(image, h: 180))),
        TextButton.icon(onPressed: uploading ? null : pick, icon: const Icon(Icons.photo), label: Text(uploading ? 'جاري المعالجة...' : 'اختيار صورة')),
        TextField(controller: name, decoration: const InputDecoration(labelText: 'اسم المنتج', border: OutlineInputBorder())),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
            value: cats.contains(category) ? category : null,
            decoration: const InputDecoration(labelText: 'القسم', border: OutlineInputBorder()),
            items: cats.map((e) => DropdownMenuItem(value: e, child: Text(e))).toList(),
            onChanged: (v) => setState(() => category = v ?? '')),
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
class ShowroomPage extends StatefulWidget {
  const ShowroomPage({super.key});
  @override
  State<ShowroomPage> createState() => _ShowroomPageState();
}

class _ShowroomPageState extends State<ShowroomPage> {
  String cat = '';
  String q = '';

  void detail(Product p) {
    showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        builder: (c) => Padding(
            padding: const EdgeInsets.all(16),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              ClipRRect(borderRadius: BorderRadius.circular(12), child: pimg(p.image, h: 220)),
              const SizedBox(height: 12),
              Text(p.name, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
              Text(fmtPrice(p.price), style: const TextStyle(fontSize: 18, color: Color(0xFFE91E63))),
              if (p.desc.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text(p.desc)),
              const SizedBox(height: 16),
              SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                      style: FilledButton.styleFrom(backgroundColor: const Color(0xFF25D366)),
                      icon: const Icon(Icons.chat),
                      label: const Text('اطلب عبر واتساب'),
                      onPressed: store.whatsapp.isEmpty
                          ? null
                          : () => openWa(store.whatsapp, 'السلام عليكم، أريد حجز: ${p.name}'))),
            ])));
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
        listenable: store,
        builder: (context, _) {
          final items = store.products.where((p) => (cat.isEmpty || p.category == cat) && p.name.contains(q)).toList();
          return Column(children: [
            Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
                color: const Color(0xFFE91E63),
                child: Row(children: [
                  Expanded(child: Text(store.shopName, style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold))),
                  if (!store.isOwner)
                    IconButton(
                        tooltip: 'دخول صاحب المحل',
                        icon: const Icon(Icons.lock_outline, color: Colors.white),
                        onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const LoginPage()))),
                ])),
            if (store.error.isNotEmpty) Container(width: double.infinity, color: Colors.amber.shade100, padding: const EdgeInsets.all(8), child: Text(store.error)),
            Padding(
                padding: const EdgeInsets.all(8),
                child: TextField(
                    onChanged: (v) => setState(() => q = v),
                    decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'ابحث...', border: OutlineInputBorder()))),
            SizedBox(
                height: 48,
                child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 8), children: [
                  for (final c in ['', ...store.cats])
                    Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: ChoiceChip(label: Text(c.isEmpty ? 'الكل' : c), selected: cat == c, onSelected: (_) => setState(() => cat = c))),
                ])),
            Expanded(
                child: items.isEmpty
                    ? const Center(child: Text('لا توجد منتجات'))
                    : RefreshIndicator(
                        onRefresh: store.load,
                        child: GridView.builder(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.all(8),
                        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 2, childAspectRatio: 0.78, crossAxisSpacing: 8, mainAxisSpacing: 8),
                        itemCount: items.length,
                        itemBuilder: (c, i) {
                          final p = items[i];
                          return GestureDetector(
                              onTap: () => detail(p),
                              child: Card(
                                  clipBehavior: Clip.antiAlias,
                                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                    Expanded(child: pimg(p.image)),
                                    Padding(
                                        padding: const EdgeInsets.all(8),
                                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                          Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.bold)),
                                          Text(fmtPrice(p.price), style: const TextStyle(color: Color(0xFFE91E63))),
                                        ])),
                                  ])));
                        }))),
          ]);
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
  late final cats = TextEditingController(text: store.cats.join('، '));
  late int days = store.startDays;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('الإعدادات')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        TextField(controller: shop, decoration: const InputDecoration(labelText: 'اسم المحل', border: OutlineInputBorder())),
        const SizedBox(height: 12),
        TextField(controller: wa, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'رقم واتساب المحل (لطلبات الزبائن)', border: OutlineInputBorder())),
        const SizedBox(height: 12),
        TextField(controller: cats, decoration: const InputDecoration(labelText: 'الأقسام (افصل بينها بفاصلة)', border: OutlineInputBorder())),
        const SizedBox(height: 12),
        DropdownButtonFormField<int>(
            value: days,
            decoration: const InputDecoration(labelText: 'يبدأ التذكير قبل الموعد بـ (أيام) — مرتين يومياً', border: OutlineInputBorder()),
            items: [for (var i = 1; i <= 14; i++) DropdownMenuItem(value: i, child: Text('$i'))],
            onChanged: (v) => setState(() => days = v ?? 4)),
        const SizedBox(height: 20),
        FilledButton.icon(
            icon: const Icon(Icons.save),
            label: const Text('حفظ'),
            onPressed: () async {
              store.shopName = shop.text.trim().isEmpty ? store.shopName : shop.text.trim();
              store.whatsapp = wa.text.trim();
              store.cats = cats.text.split(RegExp(r'[،,]')).map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
              store.startDays = days;
              try {
                await store.saveSettings();
                for (final b in store.bookings) {
                  await scheduleBooking(b);
                }
                if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تم الحفظ')));
              } catch (e) {
                if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('فشل الحفظ')));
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
