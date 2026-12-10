import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:http/http.dart' as http;
import 'package:speech_to_text/speech_to_text.dart';
import 'package:url_launcher/url_launcher.dart';

// OPTIONAL: your own backend that forwards to an LLM (never put API keys in the app).
const String kBrainUrl = ''; // e.g. https://your-server.com/ask

void main() => runApp(const FridayApp());

class FridayApp extends StatelessWidget {
  const FridayApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Friday',
        debugShowCheckedModeBanner: false,
        theme: ThemeData.dark(useMaterial3: true),
        home: const FridayHome(),
      );
}

class FridayHome extends StatefulWidget {
  const FridayHome({super.key});
  @override
  State<FridayHome> createState() => _FridayHomeState();
}

class _FridayHomeState extends State<FridayHome> {
  final SpeechToText _stt = SpeechToText();
  final FlutterTts _tts = FlutterTts();
  bool _ready = false, _listening = false;
  String _heard = '', _reply = 'Tap the mic and say "Friday, what time is it?"';
  List<Map<String, String>> _voices = [];
  int _voiceIdx = 0;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    _ready = await _stt.initialize();
    await _setupVoice();
    setState(() {});
    _say('Hi, I am Friday. How can I help?');
  }

  // ---------- Female voice ----------
  Future<void> _setupVoice() async {
    final raw = await _tts.getVoices as List;
    _voices = raw
        .map((v) => Map<String, String>.from(v as Map))
        .where((v) => (v['locale'] ?? '').toLowerCase().startsWith('en'))
        .toList();
    // Prefer voices that look female; otherwise first English voice.
    final i = _voices.indexWhere((v) {
      final n = (v['name'] ?? '').toLowerCase();
      return n.contains('female') || n.contains('-x-ena') || n.contains('-x-iob') || n.contains('-x-sfg');
    });
    _voiceIdx = i >= 0 ? i : 0;
    await _applyVoice();
    await _tts.setPitch(1.1);
    await _tts.setSpeechRate(0.5);
  }

  Future<void> _applyVoice() async {
    if (_voices.isEmpty) return;
    final v = _voices[_voiceIdx];
    await _tts.setVoice({'name': v['name']!, 'locale': v['locale']!});
  }

  // Tap the voice icon to cycle voices until you find one you like.
  Future<void> _nextVoice() async {
    if (_voices.isEmpty) return;
    _voiceIdx = (_voiceIdx + 1) % _voices.length;
    await _applyVoice();
    _say('Hi, this is Friday. Do you like this voice?');
  }

  Future<void> _say(String text) async {
    setState(() => _reply = text);
    await _tts.stop();
    await _tts.speak(text);
  }

  // ---------- Listening ----------
  Future<void> _listen() async {
    if (!_ready) return;
    await _tts.stop();
    setState(() => _listening = true);
    await _stt.listen(
      onResult: (r) {
        setState(() => _heard = r.recognizedWords);
        if (r.finalResult) {
          setState(() => _listening = false);
          _handle(r.recognizedWords);
        }
      },
      listenFor: const Duration(seconds: 15),
      pauseFor: const Duration(seconds: 3),
    );
  }

  // ---------- Brain ----------
  Future<void> _handle(String raw) async {
    var t = raw.toLowerCase().trim();
    t = t.replaceFirst(RegExp(r'^(hey |ok |okay )?friday[, ]*'), '');
    if (t.isEmpty) return _say('Yes?');

    if (t.contains('time')) {
      final n = DateTime.now();
      final h = n.hour % 12 == 0 ? 12 : n.hour % 12;
      return _say('It is $h:${n.minute.toString().padLeft(2, '0')} ${n.hour >= 12 ? 'PM' : 'AM'}');
    }
    if (t.contains('date') || t.contains('today')) {
      const m = ['January','February','March','April','May','June','July','August','September','October','November','December'];
      final n = DateTime.now();
      return _say('Today is ${m[n.month - 1]} ${n.day}, ${n.year}');
    }
    if (t.startsWith('open youtube')) return _open('https://www.youtube.com', 'Opening YouTube');
    if (t.startsWith('open whatsapp')) return _open('whatsapp://send', 'Opening WhatsApp');
    if (t.startsWith('open maps')) return _open('geo:0,0?q=', 'Opening Maps');
    if (t.startsWith('call ')) {
      final num = t.replaceAll(RegExp(r'[^0-9]'), '');
      if (num.isNotEmpty) return _open('tel:$num', 'Calling $num');
    }
    if (t.startsWith('navigate to ') || t.startsWith('directions to ')) {
      final place = t.replaceFirst(RegExp(r'^(navigate|directions) to '), '');
      return _open('geo:0,0?q=${Uri.encodeComponent(place)}', 'Navigating to $place');
    }
    if (t.startsWith('play ')) {
      final q = t.substring(5);
      return _open('https://www.youtube.com/results?search_query=${Uri.encodeComponent(q)}', 'Playing $q');
    }
    if (t.startsWith('search ') || t.startsWith('google ')) {
      final q = t.replaceFirst(RegExp(r'^(search|google) (for )?'), '');
      return _open('https://www.google.com/search?q=${Uri.encodeComponent(q)}', 'Searching for $q');
    }

    // Anything else -> your LLM backend (optional)
    if (kBrainUrl.isNotEmpty) {
      try {
        final r = await http.post(Uri.parse(kBrainUrl),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'question': t}));
        return _say(jsonDecode(r.body)['answer'] as String);
      } catch (_) {
        return _say('Sorry, I could not reach my brain right now.');
      }
    }
    _say('Sorry, I do not know that yet.');
  }

  Future<void> _open(String url, String msg) async {
    await _say(msg);
    await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  }

  // ---------- UI ----------
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Friday'), actions: [
        IconButton(icon: const Icon(Icons.record_voice_over), onPressed: _nextVoice),
      ]),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Text(_heard, style: const TextStyle(color: Colors.white54, fontSize: 16), textAlign: TextAlign.center),
          const SizedBox(height: 24),
          Text(_reply, style: const TextStyle(fontSize: 22), textAlign: TextAlign.center),
        ]),
      ),
      floatingActionButton: FloatingActionButton.large(
        onPressed: _listen,
        child: Icon(_listening ? Icons.graphic_eq : Icons.mic),
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
    );
  }
}
