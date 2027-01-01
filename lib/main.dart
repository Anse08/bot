import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

const kBg = Color(0xFF0B0E11);
const kCard = Color(0xFF181A20);
const kYellow = Color(0xFFFCD535);
const kGreen = Color(0xFF0ECB81);
const kRed = Color(0xFFF6465D);
const kGrey = Color(0xFF848E9C);

void main() => runApp(const TradingApp());

class TradingApp extends StatelessWidget {
  const TradingApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Ziban Trading Bot',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: kBg,
        colorScheme: const ColorScheme.dark(primary: kYellow, surface: kCard),
      ),
      builder: (context, child) =>
          Directionality(textDirection: TextDirection.rtl, child: child!),
      home: const Home(),
    );
  }
}

class Candle {
  final double open, high, low, close, volume;
  Candle(this.open, this.high, this.low, this.close, this.volume);
}

class Position {
  final String symbol;
  final bool futures, isLong, byBot;
  final double entry, margin, tp, sl;
  final int leverage;
  Position(this.symbol, this.futures, this.isLong, this.byBot, this.entry,
      this.margin, this.leverage, this.tp, this.sl);

  Map<String, dynamic> toJson() => {
        'symbol': symbol,
        'futures': futures,
        'isLong': isLong,
        'byBot': byBot,
        'entry': entry,
        'margin': margin,
        'leverage': leverage,
        'tp': tp,
        'sl': sl,
      };

  static Position fromJson(Map<String, dynamic> j) => Position(
      j['symbol'],
      j['futures'],
      j['isLong'],
      j['byBot'],
      (j['entry'] as num).toDouble(),
      (j['margin'] as num).toDouble(),
      j['leverage'],
      (j['tp'] as num).toDouble(),
      (j['sl'] as num).toDouble());

  double movePercent(double price) =>
      (price - entry) / entry * 100 * (isLong ? 1 : -1);
  double pnl(double price) =>
      max(-margin, margin * leverage * movePercent(price) / 100);
}

class Home extends StatefulWidget {
  const Home({super.key});

  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  static const symbols = ['BTCUSDT', 'ETHUSDT', 'BNBUSDT', 'SOLUSDT', 'XRPUSDT'];
  static const intervals = ['1m', '5m', '15m', '1h', '4h', '1d'];

  int tab = 0; // 0 فوري، 1 عقود آجلة
  String symbol = 'BTCUSDT';
  String interval = '15m';
  List<Candle> candles = [];
  int visible = 60; // عدد الشموع الظاهرة
  double scroll = 0; // عدد الشموع المسحوبة للخلف
  final Map<String, double> prices = {};
  double change24h = 0;
  String? error;
  bool busy = false;

  double balance = 10000;
  int leverage = 5;
  final amountCtrl = TextEditingController(text: '100');
  final tpCtrl = TextEditingController(text: '2');
  final slCtrl = TextEditingController(text: '1');
  final List<Position> positions = [];
  final List<String> logs = [];

  // البوت يعمل على الزوج والسوق والإطار المختارين لحظة تشغيله
  String? botKey;
  bool botArmed = true;

  Timer? timer;
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);

  bool get futures => tab == 1;
  String get currentKey => '$symbol|$interval|$tab';

  @override
  void initState() {
    super.initState();
    start();
  }

  SharedPreferences? store;

  // تحميل الرصيد والصفقات المحفوظة قبل بدء التحديث
  Future<void> start() async {
    try {
      store = await SharedPreferences.getInstance();
      final text = store!.getString('state');
      if (text != null) {
        final data = jsonDecode(text) as Map<String, dynamic>;
        final saved = (data['positions'] as List)
            .map((j) => Position.fromJson(j as Map<String, dynamic>))
            .toList();
        balance = (data['balance'] as num).toDouble();
        positions.addAll(saved);
        logs.addAll(List<String>.from(data['logs']));
      }
    } catch (e) {
      log('تعذر تحميل البيانات المحفوظة');
    }
    if (!mounted) return;
    setState(() {});
    refresh();
    timer = Timer.periodic(const Duration(seconds: 5), (_) => refresh());
  }

  void save() {
    store?.setString(
        'state',
        jsonEncode({
          'balance': balance,
          'positions': positions.map((p) => p.toJson()).toList(),
          'logs': logs,
        }));
  }

  @override
  void dispose() {
    timer?.cancel();
    client.close(force: true);
    amountCtrl.dispose();
    tpCtrl.dispose();
    slCtrl.dispose();
    super.dispose();
  }

  Future<dynamic> getJson(String path, Map<String, String> query) async {
    final uri = Uri.https('data-api.binance.vision', path, query);
    final request = await client.getUrl(uri);
    final response = await request.close().timeout(const Duration(seconds: 8));
    if (response.statusCode != 200) {
      throw HttpException('HTTP ${response.statusCode}');
    }
    final body = await response
        .transform(utf8.decoder)
        .join()
        .timeout(const Duration(seconds: 8));
    return jsonDecode(body);
  }

  Future<void> refresh() async {
    if (busy) return;
    busy = true;
    final key = currentKey;
    final sym = symbol;
    try {
      final rows = await getJson('/api/v3/klines',
          {'symbol': sym, 'interval': interval, 'limit': '1000'}) as List;
      final ticker = await getJson('/api/v3/ticker/24hr', {'symbol': sym});
      final others = <String, double>{};
      for (final s in positions.map((p) => p.symbol).toSet()) {
        if (s == sym) continue;
        final r = await getJson('/api/v3/ticker/price', {'symbol': s});
        others[s] = double.parse(r['price']);
      }
      if (!mounted) return;
      setState(() {
        prices.addAll(others);
        prices[sym] = double.parse(ticker['lastPrice']);
        if (key == currentKey) {
          candles = rows
              .map((r) => Candle(double.parse(r[1]), double.parse(r[2]),
                  double.parse(r[3]), double.parse(r[4]), double.parse(r[5])))
              .toList();
          change24h = double.parse(ticker['priceChangePercent']);
          error = null;
        }
        checkExits();
        if (key == currentKey && botKey == key) runBot();
      });
    } catch (e) {
      if (mounted) setState(() => error = 'تعذر جلب الأسعار، تحقق من الإنترنت');
    } finally {
      busy = false;
      if (mounted && key != currentKey) refresh();
    }
  }

  double? get rsi {
    const n = 14;
    if (candles.length <= n) return null;
    double gain = 0, loss = 0;
    for (var i = 1; i < candles.length; i++) {
      final d = candles[i].close - candles[i - 1].close;
      final up = max(d, 0.0), down = max(-d, 0.0);
      if (i <= n) {
        gain += up / n;
        loss += down / n;
      } else {
        gain = (gain * (n - 1) + up) / n;
        loss = (loss * (n - 1) + down) / n;
      }
    }
    if (loss == 0) return gain == 0 ? 50 : 100;
    return 100 - 100 / (1 + gain / loss);
  }

  void log(String m) {
    final t = TimeOfDay.now();
    logs.insert(0,
        '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}  $m');
    if (logs.length > 50) logs.removeLast();
  }

  void toast(String m) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(m)));

  void open(bool isLong, {bool byBot = false}) {
    final price = prices[symbol];
    final amount = double.tryParse(amountCtrl.text) ?? 0;
    final tp = double.tryParse(tpCtrl.text) ?? 0;
    final sl = double.tryParse(slCtrl.text) ?? 0;
    if (price == null || error != null) return toast('السعر غير متاح حالياً');
    if (amount <= 0 || amount > balance) return toast('المبلغ غير صالح');
    setState(() {
      balance -= amount;
      positions.insert(
          0,
          Position(symbol, futures, isLong, byBot, price, amount,
              futures ? leverage : 1, tp, sl));
      log('${byBot ? 'البوت: ' : ''}${isLong ? 'شراء' : 'بيع'} $symbol بسعر $price');
      save();
    });
  }

  void close(Position p, String reason) {
    final price = prices[p.symbol];
    if (price == null) return;
    final result = p.pnl(price);
    balance += p.margin + result;
    positions.remove(p);
    log('$reason: ${p.symbol} النتيجة ${result.toStringAsFixed(2)} USDT');
    save();
  }

  void checkExits() {
    for (final p in List.of(positions)) {
      final price = prices[p.symbol];
      if (price == null) continue;
      final move = p.movePercent(price);
      if (p.futures && p.pnl(price) <= -p.margin) {
        close(p, 'تصفية');
      } else if (p.tp > 0 && move >= p.tp) {
        close(p, 'جني أرباح');
      } else if (p.sl > 0 && move <= -p.sl) {
        close(p, 'وقف خسارة');
      }
    }
  }

  void runBot() {
    final value = rsi;
    if (value == null) return;
    if (value > 30 && value < 70) {
      botArmed = true;
      return;
    }
    if (!botArmed) return;
    botArmed = false;
    final mine = positions
        .where((p) => p.byBot && p.symbol == symbol && p.futures == futures)
        .toList();
    final buy = value <= 30;
    // إغلاق الصفقة المعاكسة للإشارة
    for (final p in mine.where((p) => p.isLong != buy).toList()) {
      close(p, 'إشارة معاكسة');
    }
    if (!mine.any((p) => p.isLong == buy) && (buy || futures)) {
      open(buy, byBot: true);
    }
  }

  void select({String? newSymbol, String? newInterval, int? newTab}) {
    setState(() {
      symbol = newSymbol ?? symbol;
      interval = newInterval ?? interval;
      tab = newTab ?? tab;
      candles = [];
      scroll = 0;
      if (botKey != null) {
        botKey = null;
        log('تم إيقاف البوت بسبب تغيير السوق أو الزوج أو الإطار');
      }
    });
    refresh();
  }

  @override
  Widget build(BuildContext context) {
    final price = prices[symbol];
    final up = change24h >= 0;
    final value = rsi;
    final shown = positions.where((p) => p.futures == futures).toList();
    return Scaffold(
      appBar: AppBar(
        backgroundColor: kBg,
        title: DropdownButton<String>(
          value: symbol,
          underline: const SizedBox(),
          dropdownColor: kCard,
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
          items: symbols
              .map((s) => DropdownMenuItem(value: s, child: Text(s)))
              .toList(),
          onChanged: (s) => select(newSymbol: s),
        ),
        actions: [
          Container(
            margin: const EdgeInsets.symmetric(horizontal: 16),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: kYellow.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(8),
            ),
            child: const Text('تجريبي', style: TextStyle(color: kYellow)),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(price?.toString() ?? '—',
                      textDirection: TextDirection.ltr,
                      style: TextStyle(
                          fontSize: 30,
                          fontWeight: FontWeight.bold,
                          color: up ? kGreen : kRed)),
                  Text('${up ? '+' : ''}${change24h.toStringAsFixed(2)}% خلال 24 ساعة',
                      style: TextStyle(color: up ? kGreen : kRed)),
                ],
              ),
              Text('RSI ${value?.toStringAsFixed(1) ?? '—'}',
                  style: const TextStyle(color: kGrey, fontSize: 16)),
            ],
          ),
          if (error != null)
            Text(error!, style: const TextStyle(color: kRed)),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: intervals
                .map((i) => InkWell(
                      onTap: () => select(newInterval: i),
                      child: Padding(
                        padding: const EdgeInsets.all(10),
                        child: Text(i,
                            style: TextStyle(
                                color: i == interval ? kYellow : kGrey,
                                fontWeight: FontWeight.bold)),
                      ),
                    ))
                .toList(),
          ),
          SizedBox(
            height: 280,
            child: candles.isEmpty
                ? const Center(child: CircularProgressIndicator())
                : chart(),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                  icon: const Icon(Icons.zoom_out),
                  onPressed: () =>
                      setState(() => visible = min(150, visible + 20))),
              IconButton(
                  icon: const Icon(Icons.zoom_in),
                  onPressed: () =>
                      setState(() => visible = max(20, visible - 20))),
              TextButton(
                  onPressed: () => setState(() => scroll = 0),
                  child: const Text('آخر سعر')),
            ],
          ),
          const SizedBox(height: 12),
          card(Column(children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('الرصيد التجريبي', style: TextStyle(color: kGrey)),
                Text('${balance.toStringAsFixed(2)} USDT'),
              ],
            ),
            const SizedBox(height: 10),
            field(amountCtrl, futures ? 'الهامش (USDT)' : 'المبلغ (USDT)'),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(child: field(tpCtrl, 'جني الأرباح %')),
              const SizedBox(width: 8),
              Expanded(child: field(slCtrl, 'وقف الخسارة %')),
            ]),
            if (futures)
              Row(children: [
                Text('الرافعة ${leverage}x'),
                Expanded(
                  child: Slider(
                    value: leverage.toDouble(),
                    min: 1,
                    max: 20,
                    divisions: 19,
                    onChanged: (v) => setState(() => leverage = v.round()),
                  ),
                ),
              ]),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(
                  child: action(futures ? 'شراء / Long' : 'شراء', kGreen,
                      () => open(true))),
              if (futures) ...[
                const SizedBox(width: 10),
                Expanded(
                    child: action('بيع / Short', kRed, () => open(false))),
              ],
            ]),
          ])),
          card(SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('البوت الآلي (RSI)'),
            subtitle: const Text('شراء عند 30 وبيع عند 70، والتطبيق مفتوح',
                style: TextStyle(color: kGrey, fontSize: 12)),
            value: botKey != null,
            onChanged: (on) => setState(() {
              botKey = on ? currentKey : null;
              botArmed = true;
              log(on ? 'تشغيل البوت على $symbol' : 'إيقاف البوت');
            }),
          )),
          card(Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('الصفقات المفتوحة (${shown.length})',
                  style: const TextStyle(fontWeight: FontWeight.bold)),
              if (shown.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(12),
                  child: Text('لا توجد صفقات', style: TextStyle(color: kGrey)),
                ),
              ...shown.map(positionTile),
            ],
          )),
          card(ExpansionTile(
            tilePadding: EdgeInsets.zero,
            shape: const Border(),
            title: const Text('سجل العمليات'),
            children: logs
                .map((l) => Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        child: Text(l,
                            style: const TextStyle(color: kGrey, fontSize: 12)),
                      ),
                    ))
                .toList(),
          )),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        backgroundColor: kCard,
        selectedIndex: tab,
        onDestinationSelected: (i) => select(newTab: i),
        destinations: const [
          NavigationDestination(
              icon: Icon(Icons.currency_exchange), label: 'فوري'),
          NavigationDestination(
              icon: Icon(Icons.candlestick_chart), label: 'عقود آجلة'),
        ],
      ),
    );
  }

  Widget chart() {
    return LayoutBuilder(builder: (context, box) {
      final count = min(visible, candles.length);
      final maxScroll = (candles.length - count).toDouble();
      final offset = min(scroll, maxScroll).round();
      final end = candles.length - offset;
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        // السحب لليمين يعرض الشموع الأقدم
        onHorizontalDragUpdate: (d) => setState(() {
          final step = (box.maxWidth - 64) / count;
          scroll = (scroll + d.delta.dx / step).clamp(0.0, maxScroll).toDouble();
        }),
        child: CustomPaint(
          size: Size(box.maxWidth, box.maxHeight),
          painter: ChartPainter(candles.sublist(end - count, end), offset == 0),
        ),
      );
    });
  }

  Widget positionTile(Position p) {
    final price = prices[p.symbol] ?? p.entry;
    final result = p.pnl(price);
    final side = p.futures ? '${p.isLong ? 'Long' : 'Short'} ${p.leverage}x' : 'شراء';
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text('${p.symbol}  $side'),
      subtitle: Text('الدخول ${p.entry}\nالمبلغ ${p.margin} USDT',
          style: const TextStyle(color: kGrey, fontSize: 12)),
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        Text('${result >= 0 ? '+' : ''}${result.toStringAsFixed(2)}',
            textDirection: TextDirection.ltr,
            style: TextStyle(color: result >= 0 ? kGreen : kRed, fontSize: 15)),
        TextButton(
          onPressed: () => setState(() => close(p, 'إغلاق يدوي')),
          child: const Text('إغلاق'),
        ),
      ]),
    );
  }

  Widget card(Widget child) => Container(
        margin: const EdgeInsets.only(bottom: 12),
        child: Material(
          color: kCard,
          borderRadius: BorderRadius.circular(14),
          child: Padding(padding: const EdgeInsets.all(14), child: child),
        ),
      );

  Widget field(TextEditingController c, String label) => TextField(
        controller: c,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(
          labelText: label,
          filled: true,
          fillColor: kBg,
          isDense: true,
          border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: BorderSide.none),
        ),
      );

  Widget action(String text, Color color, VoidCallback onTap) => FilledButton(
        onPressed: onTap,
        style: FilledButton.styleFrom(
          backgroundColor: color,
          foregroundColor: Colors.white,
          minimumSize: const Size.fromHeight(48),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        ),
        child: Text(
            text, style: const TextStyle(fontWeight: FontWeight.bold)),
      );
}

class ChartPainter extends CustomPainter {
  final List<Candle> data;
  final bool showLastPrice;

  ChartPainter(this.data, this.showLastPrice);

  @override
  void paint(Canvas canvas, Size size) {
    if (data.isEmpty) return;

    const axis = 64.0;
    final width = size.width - axis;
    final priceHeight = size.height * 0.78;
    final hi = data.map((c) => c.high).reduce(max);
    final lo = data.map((c) => c.low).reduce(min);
    final range = hi == lo ? 1.0 : hi - lo;
    final maxVol = max(data.map((c) => c.volume).reduce(max), 1e-9);
    double y(double price) => 8 + (hi - price) / range * (priceHeight - 16);

    void label(String text, double top, Color color) {
      final painter = TextPainter(
        text: TextSpan(
            text: text, style: TextStyle(color: color, fontSize: 10)),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: axis);
      painter.paint(canvas, Offset(width + 4, top - painter.height / 2));
    }

    final grid = Paint()..color = Colors.white10;
    final decimals = hi < 10 ? 4 : 2;
    for (var i = 0; i <= 4; i++) {
      final price = hi - range * i / 4;
      canvas.drawLine(Offset(0, y(price)), Offset(width, y(price)), grid);
      label(price.toStringAsFixed(decimals), y(price), kGrey);
    }

    final step = width / data.length;
    for (var i = 0; i < data.length; i++) {
      final candle = data[i];
      final color = candle.close >= candle.open ? kGreen : kRed;
      final x = step * i + step / 2;
      final paint = Paint()..color = color;
      canvas.drawLine(
          Offset(x, y(candle.high)), Offset(x, y(candle.low)), paint);
      final top = y(max(candle.open, candle.close));
      final bottom = max(y(min(candle.open, candle.close)), top + 1);
      canvas.drawRect(
          Rect.fromLTRB(x - step * 0.35, top, x + step * 0.35, bottom), paint);
      final volumeTop = size.height -
          candle.volume / maxVol * (size.height - priceHeight - 4);
      canvas.drawRect(
          Rect.fromLTRB(
              x - step * 0.35, volumeTop, x + step * 0.35, size.height),
          Paint()..color = color.withValues(alpha: 0.4));
    }

    if (showLastPrice) {
      final last = data.last;
      final lastColor = last.close >= last.open ? kGreen : kRed;
      canvas.drawLine(
          Offset(0, y(last.close)),
          Offset(width, y(last.close)),
          Paint()..color = lastColor.withValues(alpha: 0.6));
      label(last.close.toStringAsFixed(decimals), y(last.close), lastColor);
    }
  }

  @override
  bool shouldRepaint(ChartPainter old) =>
      old.data != data || old.showLastPrice != showLastPrice;
}
