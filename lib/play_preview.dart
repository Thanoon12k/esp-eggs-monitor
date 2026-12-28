import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'chart.dart';

const playPreview = bool.fromEnvironment('PLAY_PREVIEW', defaultValue: false);
const previewPolicy = 'https://thanoon12k.github.io/app-privacy-policies/eggs/';

/// Isolated in-memory demonstration. No device discovery, network calls,
/// hardware commands, background services, or permissions.
class IncubatorPreview extends StatefulWidget {
  const IncubatorPreview({super.key});
  @override
  State<IncubatorPreview> createState() => _IncubatorPreviewState();
}

class _IncubatorPreviewState extends State<IncubatorPreview> {
  bool ar = true;
  double temperature = 37.3, humidity = 54;
  int eggs = 24, turned = 0;
  bool lamp = false, fan = true;

  String words(String arabic, String en) => ar ? arabic : en;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: words('حاضنة البيض – معاينة', 'Egg Incubator Preview'),
    debugShowCheckedModeBanner: false,
    theme: ThemeData(useMaterial3: true, colorSchemeSeed: Colors.orange),
    home: Directionality(
      textDirection: ar ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
        appBar: AppBar(
          title: Text(words('حاضنة البيض', 'Egg Incubator')),
          actions: [TextButton(onPressed: () => setState(() => ar = !ar), child: Text(ar ? 'English' : 'العربية'))],
        ),
        body: Builder(builder: (context) => ListView(padding: const EdgeInsets.all(18), children: [
          Card(color: Theme.of(context).colorScheme.secondaryContainer, child: Padding(
            padding: const EdgeInsets.all(16),
            child: Text(words(
              'معاينة محاكاة فقط. جميع القياسات والضوابط أدناه وهمية؛ لا تتصل بجهاز حقيقي أو تتحكم به، ولا توفر إنذارات أو ضماناً لسلامة الحاضنة.',
              'SIMULATION ONLY. All readings and controls below are simulated; no real device connection or control, no alarms or safety guarantee.',
            )),
          )),
          const SizedBox(height: 16),
          Text(words('متابعة القراءات التجريبية', 'Sample monitoring'), style: Theme.of(context).textTheme.titleLarge),
          Row(children: [
            Expanded(child: Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(children: [
              const Icon(Icons.thermostat, size: 32),
              Text('${temperature.toStringAsFixed(1)}°', style: Theme.of(context).textTheme.headlineMedium),
              Text(words('حرارة افتراضية', 'Sample temperature')),
            ])))),
            Expanded(child: Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(children: [
              const Icon(Icons.water_drop_outlined, size: 32),
              Text('${humidity.round()}%', style: Theme.of(context).textTheme.headlineMedium),
              Text(words('رطوبة افتراضية', 'Sample humidity')),
            ])))),
          ]),
          const SizedBox(height: 12),
          Text(words('غيّر قيماً وهمية لتجربة الواجهة', 'Adjust simulated readings')),
          Slider(value: temperature, min: 35, max: 40, divisions: 50, onChanged: (v) => setState(() => temperature = v)),
          Slider(value: humidity, min: 30, max: 90, divisions: 60, onChanged: (v) => setState(() => humidity = v)),
          SwitchListTile(title: Text(words('مصباح افتراضي', 'Simulated lamp')), value: lamp, onChanged: (v) => setState(() => lamp = v)),
          SwitchListTile(title: Text(words('مروحة افتراضية', 'Simulated fan')), value: fan, onChanged: (v) => setState(() => fan = v)),
          const Divider(),
          ListTile(leading: const Icon(Icons.egg), title: Text(words('دفعة تجريبية', 'Sample batch')), subtitle: Text(words('عدد البيض الافتراضي: $eggs', 'Sample eggs: $eggs')), trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            IconButton(tooltip: words('ناقص', 'Decrease count'), onPressed: eggs > 0 ? () => setState(() => eggs--) : null, icon: const Icon(Icons.remove)),
            IconButton(tooltip: words('زائد', 'Increase count'), onPressed: () => setState(() => eggs++), icon: const Icon(Icons.add)),
          ])),
          FilledButton.icon(icon: const Icon(Icons.check), onPressed: () => setState(() => turned++), label: Text(words('تسجيل تقليب افتراضي ($turned)', 'Log sample turning ($turned)'))),
          const SizedBox(height: 16),
          Text(words('مخطط بيانات وهمية', 'Simulated data chart'), style: Theme.of(context).textTheme.titleMedium),
          LineChart(points: [for (var i = 0; i < 8; i++) (DateTime(2026, 1, 1, i), (i % 4) * 0.1 + 37.1)], color: Colors.orange, target: 37.5, unit: '°'),
          TextButton(onPressed: () => setState(() { temperature = 37.3; humidity = 54; eggs = 24; turned = 0; lamp = false; fan = true; }), child: Text(words('إعادة بيانات المعاينة', 'Reset demo'))),
          TextButton(onPressed: () => launchUrl(Uri.parse(previewPolicy), mode: LaunchMode.externalApplication), child: Text(words('سياسة الخصوصية', 'Privacy policy'))),
        ])),
      ),
    ),
  );
}
