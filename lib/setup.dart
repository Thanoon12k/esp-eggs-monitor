import 'package:flutter/material.dart';
import 'main.dart';
import 'strings.dart';

/// Pair only with the read credential provided during the secure USB provisioning.
class SetupScreen extends StatefulWidget {
  const SetupScreen({super.key});
  @override
  State<SetupScreen> createState() => _SetupScreenState();
}
class _SetupScreenState extends State<SetupScreen> {
  final _key = TextEditingController();
  bool _busy = false;
  String? _error;
  @override
  void dispose() { _key.dispose(); super.dispose(); }
  Future<void> _connect() async {
    setState(() { _busy = true; _error = null; });
    final ok = await incubator.pair(_key.text);
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (!ok) _error = lang.isAr ? 'تأكد من مفتاح القراءة والاتصال بالإنترنت. يجب تجهيز الحاضنة أولاً.' : 'Check the reader key and Internet connection. Provision the incubator first.';
    });
  }
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(actions: [TextButton(onPressed: () => lang.value=lang.isAr?'en':'ar',child: Text(lang.isAr?'English':'العربية'))]),
    body: ListView(padding: const EdgeInsets.all(24),children: [
      Center(child: ClipRRect(borderRadius: BorderRadius.circular(28),child:const Image(image:AssetImage('assets/icon.png'),width:112,height:112))),
      const SizedBox(height:20),
      Text(tr('setup_title'),textAlign:TextAlign.center,style:Theme.of(context).textTheme.headlineSmall),
      const SizedBox(height:24),
      Text(lang.isAr?'جهّز الحاضنة عبر USB باستخدام النسخة الآمنة من برنامج ESP32. تحتاج اتصالاً بالإنترنت لمراقبة الحرارة والرطوبة الحقيقية. الحاضنة تتحكم حرارياً بنفسها دون الهاتف.':'Provision the incubator by USB using the secure ESP32 firmware. Internet is required to monitor real temperature and humidity; the controller regulates temperature independently.'),
      const SizedBox(height:16),
      TextField(controller:_key,obscureText:true,enableSuggestions:false,autocorrect:false,textDirection:TextDirection.ltr,decoration:InputDecoration(labelText:lang.isAr?'مفتاح القراءة':'Reader key')),
      const SizedBox(height:16),
      FilledButton(onPressed:_busy?null:_connect,child:Text(_busy?tr('searching'):tr('connect'))),
      if (_error!=null) Text(_error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),
      const SizedBox(height:16),
      Text(lang.isAr?'نسخة اختبار. لا تعتمد على الهاتف كجهاز حماية، واستعمل حماية حرارية مستقلة.':'Test release. Do not rely on the phone as a safety device; independent thermal protection is required.'),
    ]),
  );
}
