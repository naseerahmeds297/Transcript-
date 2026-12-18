import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

void main() => runApp(const App());

class App extends StatelessWidget {
  const App({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Video Transcript',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(colorSchemeSeed: Colors.deepPurple, useMaterial3: true),
        home: const Home(),
      );
}

class Home extends StatefulWidget {
  const Home({super.key});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  final link = TextEditingController();
  final keyCtl = TextEditingController();
  String lang = 'auto';
  bool roman = true;
  bool busy = false;
  String status = '';
  String result = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final p = await SharedPreferences.getInstance();
    keyCtl.text = p.getString('key') ?? '';
    if (mounted) setState(() {});
  }

  Future<void> _saveKey() async {
    final p = await SharedPreferences.getInstance();
    await p.setString('key', keyCtl.text.trim());
  }

  void _msg(String m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  Future<void> _go(Future<File?> Function() getFile) async {
    if (keyCtl.text.trim().isEmpty) {
      _msg('Pehle Groq API key daalo');
      return;
    }
    await _saveKey();
    setState(() {
      busy = true;
      result = '';
      status = 'Starting...';
    });
    try {
      final f = await getFile();
      if (f == null) {
        setState(() => busy = false);
        return;
      }
      final mb = f.lengthSync() / 1048576;
      if (mb > 24.5) {
        throw 'File ${mb.toStringAsFixed(1)} MB hai. Limit 25 MB hai.';
      }
      setState(() => status = 'Transcribing...');
      final text = await _transcribe(f);
      setState(() => result = text);
    } catch (e) {
      _msg('$e');
    }
    if (mounted) {
      setState(() {
        busy = false;
        status = '';
      });
    }
  }

  Future<File?> _fromLink() async {
    final url = link.text.trim();
    if (url.isEmpty) throw 'Pehle link paste karo';
    if (!(url.contains('youtube.com') || url.contains('youtu.be'))) {
      throw 'Instagram link direct nahi chalta. Reel ko downloader app se download karo, phir "Pick video" dabao.';
    }
    final yt = YoutubeExplode();
    try {
      setState(() => status = 'Audio download ho raha hai...');
      final m = await yt.videos.streamsClient.getManifest(url);
      final list = m.audioOnly.toList()
        ..sort((a, b) => a.bitrate.bitsPerSecond.compareTo(b.bitrate.bitsPerSecond));
      if (list.isEmpty) throw 'Audio nahi mila';
      final s = list.first;
      final dir = await getTemporaryDirectory();
      final ext = s.container.name == 'mp4' ? 'm4a' : 'webm';
      final f = File('${dir.path}/yt_audio.$ext');
      final sink = f.openWrite();
      await yt.videos.streamsClient.get(s).pipe(sink);
      return f;
    } finally {
      yt.close();
    }
  }

  Future<File?> _pick() async {
    final x = await ImagePicker().pickVideo(source: ImageSource.gallery);
    if (x == null) return null;
    return File(x.path);
  }

  Future<String> _transcribe(File f) async {
    final req = http.MultipartRequest(
        'POST', Uri.parse('https://api.groq.com/openai/v1/audio/transcriptions'));
    req.headers['Authorization'] = 'Bearer ${keyCtl.text.trim()}';
    req.fields['model'] = 'whisper-large-v3-turbo';
    req.fields['response_format'] = 'json';
    req.fields['temperature'] = '0';
    if (lang != 'auto') req.fields['language'] = lang;
    if (roman && (lang == 'auto' || lang == 'hi')) {
      req.fields['prompt'] =
          'Yeh Hinglish hai. Roman script mein likho, jaise: aaj hum seekhenge ki video kaise banate hain.';
    }
    req.files.add(await http.MultipartFile.fromPath('file', f.path));
    final res = await http.Response.fromStream(await req.send());
    if (res.statusCode != 200) {
      throw 'Error ${res.statusCode}: ${res.body}';
    }
    return (jsonDecode(utf8.decode(res.bodyBytes))['text'] as String).trim();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Video Transcript')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            controller: keyCtl,
            obscureText: true,
            decoration: const InputDecoration(
              labelText: 'Groq API key (free, console.groq.com)',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          Row(children: [
            const Text('Language: '),
            const SizedBox(width: 8),
            DropdownButton<String>(
              value: lang,
              items: const [
                DropdownMenuItem(value: 'auto', child: Text('Auto')),
                DropdownMenuItem(value: 'en', child: Text('English')),
                DropdownMenuItem(value: 'hi', child: Text('Hindi')),
                DropdownMenuItem(value: 'te', child: Text('Telugu')),
                DropdownMenuItem(value: 'ur', child: Text('Urdu')),
              ],
              onChanged: (v) => setState(() => lang = v ?? 'auto'),
            ),
          ]),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Hinglish (Roman script)'),
            value: roman,
            onChanged: (v) => setState(() => roman = v),
          ),
          const Divider(),
          TextField(
            controller: link,
            decoration: const InputDecoration(
              labelText: 'YouTube video link',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: busy ? null : () => _go(_fromLink),
            icon: const Icon(Icons.link),
            label: const Text('Transcribe link'),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: busy ? null : () => _go(_pick),
            icon: const Icon(Icons.video_file),
            label: const Text('Pick video from phone'),
          ),
          const SizedBox(height: 16),
          if (busy) ...[
            const LinearProgressIndicator(),
            const SizedBox(height: 8),
            Text(status),
          ],
          if (result.isNotEmpty) ...[
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('${result.split(RegExp(r"\s+")).length} words'),
                TextButton.icon(
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: result));
                    _msg('Copied');
                  },
                  icon: const Icon(Icons.copy),
                  label: const Text('Copy'),
                ),
              ],
            ),
            SelectableText(result, style: const TextStyle(fontSize: 16, height: 1.5)),
          ],
        ],
      ),
    );
  }
}
