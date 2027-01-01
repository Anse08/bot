0import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
// ملاحظة: للربط الفعلي مع Binance أو Bitget، ستحتاج إضافة مكتبات http و crypto في pubspec.yaml

void main() {
  runApp(const TradingBotApp());
}

class TradingBotApp extends StatelessWidget {
  const TradingBotApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Ziban Trading Bot',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: const Color(0xFF0B0E11),
        cardColor: const Color(0xFF181A20),
        primaryColor: const Color(0xFFFCD535), // لون مشابه لبايننس
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFFFCD535),
          secondary: Color(0xFF0ECB81),
        ),
      ),
      home: const BotDashboard(),
    );
  }
}

class BotDashboard extends StatefulWidget {
  const BotDashboard({super.key});

  @override
  State<BotDashboard> createState() => _BotDashboardState();
}

class _BotDashboardState extends State<BotDashboard> {
  // إعدادات المنصة والمفاتيح
  String selectedExchange = 'Binance';
  String tradeMode = 'Futures'; // Spot أو Futures
  final TextEditingController apiKeyController = TextEditingController();
  final TextEditingController secretKeyController = TextEditingController();

  // إعدادات الصفقة والاستراتيجية
  String symbol = 'BTCUSDT';
  double investmentUsdt = 50.0;
  int leverage = 5;
  double rsiBuyLevel = 30.0;
  double rsiSellLevel = 70.0;
  double takeProfitPercent = 2.0;
  double stopLossPercent = 1.0;

  // حالة البوت
  bool isRunning = false;
  Timer? _botTimer;
  List<String> logs = [
    '[النظام] البوت جاهز. أدخل مفاتيح الـ API واضبط الاستراتيجية.'
  ];

  void _addLog(String message) {
    final now = DateTime.now();
    final timeStr =
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}:${now.second.toString().padLeft(2, '0')}';
    setState(() {
      logs.insert(0, '[$timeStr] $message');
    });
  }

  void _toggleBot() {
    if (isRunning) {
      _botTimer?.cancel();
      setState(() => isRunning = false);
      _addLog('تم إيقاف البوت.');
      return;
    }

    if (apiKeyController.text.isEmpty || secretKeyController.text.isEmpty) {
      _addLog('تحذير: يرجى إدخال API Key و Secret Key أولاً (الوضع التجريبي مفعل الآن).');
    }

    setState(() => isRunning = true);
    _addLog('بدء تشغيل البوت على $selectedExchange | الوضع: $tradeMode | الزوج: $symbol');

    // محاكاة فحص السوق كل 5 ثوانٍ (تُستبدل بدالة جلب السعر ومؤشر RSI الحقيقية)
    _botTimer = Timer.periodic(const Duration(seconds: 5), (timer) {
      _checkStrategy();
    });
  }

  void _checkStrategy() {
    // هنا يتم وضع منطق الاستراتيجية الحقيقي بعد ربط الـ API
    // مثال: جلب الشموع -> حساب RSI -> تنفيذ الأمر
    final mockRsi = 25 + (DateTime.now().second % 55);
    _addLog('فحص السوق... $symbol | RSI الحالي: $mockRsi');

    if (mockRsi <= rsiBuyLevel) {
      _executeOrder('BUY (شراء / Long)', mockRsi.toDouble());
    } else if (mockRsi >= rsiSellLevel && tradeMode == 'Futures') {
      _executeOrder('SELL (بيع / Short)', mockRsi.toDouble());
    }
  }

  void _executeOrder(String side, double rsi) {
    final posSize =
        tradeMode == 'Futures' ? investmentUsdt * leverage : investmentUsdt;
    _addLog(
      'تنفيذ إشارة $side على $symbol! (RSI: $rsi) | حجم المركز: \$$posSize | TP: $takeProfitPercent% | SL: $stopLossPercent%',
    );
    // هنا يتم استدعاء دالة توقيع HMAC-SHA256 وإرسال الطلب إلى endpoint المنصة
  }

  @override
  void dispose() {
    _botTimer?.cancel();
    apiKeyController.dispose();
    secretKeyController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFF181A20),
        title: const Text('بوت التداول الآلي'),
        actions: [
          Container(
            margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: isRunning
                  ? const Color(0xFF0ECB81).withOpacity(0.2)
                  : Colors.red.withOpacity(0.2),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Center(
              child: Text(
                isRunning ? 'يعمل' : 'متوقف',
                style: TextStyle(
                  color: isRunning ? const Color(0xFF0ECB81) : Colors.redAccent,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          )
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 1. بطاقة ربط المنصة والـ API
            _buildCard(
              title: '1. إعدادات المنصة و API',
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          value: selectedExchange,
                          decoration: const InputDecoration(labelText: 'المنصة'),
                          items: ['Binance', 'Bitget']
                              .map((e) => DropdownMenuItem(value: e, child: Text(e)))
                              .toList(),
                          onChanged: isRunning
                              ? null
                              : (val) => setState(() => selectedExchange = val!),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          value: tradeMode,
                          decoration: const InputDecoration(labelText: 'نوع التداول'),
                          items: ['Spot', 'Futures']
                              .map((e) => DropdownMenuItem(
                                  value: e,
                                  child: Text(e == 'Spot' ? 'فوري (Spot)' : 'عقود آجلة')))
                              .toList(),
                          onChanged: isRunning
                              ? null
                              : (val) => setState(() => tradeMode = val!),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: apiKeyController,
                    enabled: !isRunning,
                    decoration: const InputDecoration(
                      labelText: 'API Key',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: secretKeyController,
                    enabled: !isRunning,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: 'Secret Key',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 12),

            // 2. بطاقة الاستراتيجية
            _buildCard(
              title: '2. الاستراتيجية (RSI + إدارة المخاطر)',
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: TextFormField(
                          initialValue: symbol,
                          enabled: !isRunning,
                          decoration: const InputDecoration(labelText: 'الزوج (مثال: BTCUSDT)'),
                          onChanged: (v) => symbol = v.toUpperCase(),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextFormField(
                          initialValue: investmentUsdt.toString(),
                          enabled: !isRunning,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(labelText: 'المبلغ (USDT)'),
                          onChanged: (v) =>
                              investmentUsdt = double.tryParse(v) ?? investmentUsdt,
                        ),
                      ),
                    ],
                  ),
                  if (tradeMode == 'Futures') ...[
                    const SizedBox(height: 10),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('الرافعة المالية (Leverage): ${leverage}x'),
                        Slider(
                          value: leverage.toDouble(),
                          min: 1,
                          max: 20,
                          divisions: 19,
                          label: '${leverage}x',
                          onChanged: isRunning
                              ? null
                              : (val) => setState(() => leverage = val.toInt()),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: TextFormField(
                          initialValue: takeProfitPercent.toString(),
                          enabled: !isRunning,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(labelText: 'جني الأرباح TP %'),
                          onChanged: (v) =>
                              takeProfitPercent = double.tryParse(v) ?? 2.0,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextFormField(
                          initialValue: stopLossPercent.toString(),
                          enabled: !isRunning,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(labelText: 'وقف الخسارة SL %'),
                          onChanged: (v) =>
                              stopLossPercent = double.tryParse(v) ?? 1.0,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            const SizedBox(height: 16),

            // زر التشغيل / الإيقاف
            ElevatedButton(
              onPressed: _toggleBot,
              style: ElevatedButton.styleFrom(
                backgroundColor:
                    isRunning ? Colors.redAccent : const Color(0xFF0ECB81),
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              child: Text(
                isRunning ? 'إيقاف البوت' : 'تشغيل البوت الآن',
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                ),
              ),
            ),

            const SizedBox(height: 16),

            // 3. سجل العمليات (Console)
            _buildCard(
              title: '3. سجل العمليات المباشر',
              child: SizedBox(
                height: 180,
                child: ListView.builder(
                  itemCount: logs.length,
                  itemBuilder: (context, index) => Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Text(
                      logs[index],
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 12,
                        color: Color(0xFF0ECB81),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCard({required String title, required Widget child}) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF181A20),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 14,
              color: Color(0xFFFCD535),
            ),
          ),
          const Divider(color: Colors.white10),
          child,
        ],
      ),
    );
  }
}
