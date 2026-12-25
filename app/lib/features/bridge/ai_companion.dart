import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import '../../theme/prussian_blossom_theme.dart';
import '../../widgets/mac_motion.dart';

/// User-owned BYOK (Bring Your Own Key) AI endpoint settings.
/// Works with OpenAI, Gemini OpenAI-compat, DeepSeek, SiliconFlow, or local Ollama.
class RoseAiConfig {
  const RoseAiConfig({
    this.baseUrl = 'https://api.openai.com/v1',
    this.apiKey = '',
    this.model = 'gpt-4o-mini',
  });

  final String baseUrl;
  final String apiKey;
  final String model;

  bool get isConfigured => baseUrl.trim().isNotEmpty && model.trim().isNotEmpty;

  Map<String, dynamic> toJson() => {
        'base_url': baseUrl,
        'api_key': apiKey,
        'model': model,
      };

  static RoseAiConfig fromJson(Map<String, dynamic> j) => RoseAiConfig(
        baseUrl: (j['base_url'] as String?) ?? 'https://api.openai.com/v1',
        apiKey: (j['api_key'] as String?) ?? '',
        model: (j['model'] as String?) ?? 'gpt-4o-mini',
      );

  static Future<File?> _configFile() async {
    try {
      final dir = await getApplicationSupportDirectory();
      return File('${dir.path}${Platform.pathSeparator}rosepdf_ai_config.json');
    } catch (_) {
      return null;
    }
  }

  static Future<RoseAiConfig> load() async {
    final file = await _configFile();
    if (file == null || !file.existsSync()) return const RoseAiConfig();
    try {
      final raw = jsonDecode(await file.readAsString());
      if (raw is Map<String, dynamic>) return fromJson(raw);
    } catch (_) {}
    return const RoseAiConfig();
  }

  Future<void> save() async {
    final file = await _configFile();
    if (file == null) return;
    await file.writeAsString(jsonEncode(toJson()));
  }
}

/// Pure dart:io SSE streaming client for OpenAI-compatible Chat Completions
/// (including vision/multimodal PNG formula explanation).
class RoseAiClient {
  static Stream<String> streamCompletion({
    required RoseAiConfig config,
    required String prompt,
    String? quotedText,
    Uint8List? imagePngBytes,
  }) async* {
    final cleanBase = config.baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    final endpoint = cleanBase.endsWith('/chat/completions')
        ? Uri.parse(cleanBase)
        : Uri.parse('$cleanBase/chat/completions');

    final userContent = <Map<String, dynamic>>[];
    final textBuf = StringBuffer(prompt);
    if (quotedText != null && quotedText.trim().isNotEmpty) {
      textBuf.writeln('\n\n原文摘录：\n"""\n${quotedText.trim()}\n"""');
    }
    userContent.add({'type': 'text', 'text': textBuf.toString()});

    if (imagePngBytes != null && imagePngBytes.isNotEmpty) {
      final b64 = base64Encode(imagePngBytes);
      userContent.add({
        'type': 'image_url',
        'image_url': {'url': 'data:image/png;base64,$b64'},
      });
    }

    final payload = <String, dynamic>{
      'model': config.model.trim(),
      'stream': true,
      'messages': [
        {
          'role': 'system',
          'content':
              '你是 RosePDF 的学术论文与精读伴读助手。请使用清晰、精准的中文回答，数学公式使用简洁记号，直击核心直觉与推导步骤，避免空泛客套。',
        },
        {
          'role': 'user',
          'content': imagePngBytes != null ? userContent : textBuf.toString(),
        },
      ],
    };

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
    try {
      final req = await client.postUrl(endpoint);
      req.headers.contentType = ContentType.json;
      if (config.apiKey.trim().isNotEmpty) {
        req.headers.set(
          HttpHeaders.authorizationHeader,
          'Bearer ${config.apiKey.trim()}',
        );
      }
      req.add(utf8.encode(jsonEncode(payload)));

      final res = await req.close();
      if (res.statusCode < 200 || res.statusCode >= 300) {
        final body = await res.transform(utf8.decoder).join();
        throw HttpException('HTTP ${res.statusCode}: $body');
      }

      await for (final line in res
          .transform(utf8.decoder)
          .transform(const LineSplitter())) {
        final trimmed = line.trim();
        if (trimmed.isEmpty || !trimmed.startsWith('data:')) continue;
        final data = trimmed.substring(5).trim();
        if (data == '[DONE]') break;
        try {
          final parsed = jsonDecode(data) as Map<String, dynamic>;
          final choices = parsed['choices'] as List?;
          if (choices != null && choices.isNotEmpty) {
            final delta =
                (choices.first as Map<String, dynamic>)['delta']
                    as Map<String, dynamic>?;
            final content = delta?['content'] as String?;
            if (content != null && content.isNotEmpty) {
              yield content;
            }
          }
        } catch (_) {
          // Ignore malformed keepalive chunks.
        }
      }
    } finally {
      client.close(force: true);
    }
  }
}

/// Prussian Cyanotype Liquid Glass BYOK AI Translation & Formula Companion Sheet.
class AiCompanionSheet extends StatefulWidget {
  const AiCompanionSheet({
    super.key,
    required this.quotedText,
    this.clipImageBytes,
    required this.pageNumber,
    required this.onSaveAsNote,
    required this.onClose,
  });

  final String? quotedText;
  final Uint8List? clipImageBytes;
  final int pageNumber;
  final ValueChanged<String> onSaveAsNote;
  final VoidCallback onClose;

  @override
  State<AiCompanionSheet> createState() => _AiCompanionSheetState();
}

class _AiCompanionSheetState extends State<AiCompanionSheet> {
  RoseAiConfig _config = const RoseAiConfig();
  bool _showSettings = false;
  bool _loading = false;
  String _answer = '';
  String? _error;
  StreamSubscription<String>? _sub;

  final TextEditingController _questionCtrl = TextEditingController();
  final TextEditingController _baseUrlCtrl = TextEditingController();
  final TextEditingController _apiKeyCtrl = TextEditingController();
  final TextEditingController _modelCtrl = TextEditingController();

  static const _presets = <(String, String)>[
    ('精准翻译', '请将这段学术内容精准流畅地翻译成中文，保留专业术语英文对照。'),
    ('公式推导', '请逐步拆解其中的数学符号含义、核心推导逻辑与几何/算法直觉。'),
    ('提炼要点', '请用 3 条简洁要点总结核心观点与结论。'),
    ('局限质疑', '请分析这段方法或结论的隐含假设、边界条件与潜在局限。'),
  ];

  @override
  void initState() {
    super.initState();
    _loadConfig();
  }

  Future<void> _loadConfig() async {
    final cfg = await RoseAiConfig.load();
    if (!mounted) return;
    setState(() {
      _config = cfg;
      _baseUrlCtrl.text = cfg.baseUrl;
      _apiKeyCtrl.text = cfg.apiKey;
      _modelCtrl.text = cfg.model;
      _showSettings = cfg.apiKey.trim().isEmpty &&
          !cfg.baseUrl.contains('localhost') &&
          !cfg.baseUrl.contains('127.0.0.1');
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    _questionCtrl.dispose();
    _baseUrlCtrl.dispose();
    _apiKeyCtrl.dispose();
    _modelCtrl.dispose();
    super.dispose();
  }

  Future<void> _saveSettings() async {
    final next = RoseAiConfig(
      baseUrl: _baseUrlCtrl.text.trim().isEmpty
          ? 'https://api.openai.com/v1'
          : _baseUrlCtrl.text.trim(),
      apiKey: _apiKeyCtrl.text.trim(),
      model: _modelCtrl.text.trim().isEmpty
          ? 'gpt-4o-mini'
          : _modelCtrl.text.trim(),
    );
    await next.save();
    if (!mounted) return;
    MacMotion.hapticTick();
    setState(() {
      _config = next;
      _showSettings = false;
      _error = null;
    });
  }

  void _ask(String prompt) {
    if (prompt.trim().isEmpty) return;
    if (!_config.isConfigured) {
      setState(() {
        _showSettings = true;
        _error = '请先配置你的 BYOK API 接口与模型名称';
      });
      return;
    }

    _sub?.cancel();
    MacMotion.hapticTick();
    setState(() {
      _loading = true;
      _answer = '';
      _error = null;
      _showSettings = false;
    });

    _sub = RoseAiClient.streamCompletion(
      config: _config,
      prompt: prompt,
      quotedText: widget.quotedText,
      imagePngBytes: widget.clipImageBytes,
    ).listen(
      (chunk) {
        if (mounted) setState(() => _answer += chunk);
      },
      onError: (Object err) {
        if (mounted) {
          setState(() {
            _loading = false;
            _error = '请求失败：$err';
          });
        }
      },
      onDone: () {
        if (mounted) setState(() => _loading = false);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.rose;
    final textTheme = Theme.of(context).textTheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Floating Header (zero straight dividers)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 12, 8),
          child: Row(
            children: [
              Icon(Icons.auto_awesome_rounded, size: 17, color: p.primary),
              const SizedBox(width: 7),
              Text(
                'AI 伴读 · p.${widget.pageNumber}',
                style: textTheme.bodyMedium?.copyWith(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const Spacer(),
              MacIconButton(
                icon: Icons.tune_rounded,
                tooltip: '配置 BYOK API Key',
                active: _showSettings,
                size: 28,
                iconSize: 16,
                circular: true,
                onPressed: () => setState(() => _showSettings = !_showSettings),
              ),
              const SizedBox(width: 2),
              MacIconButton(
                icon: Icons.close_rounded,
                tooltip: '关闭 AI 伴读',
                size: 28,
                iconSize: 15,
                circular: true,
                onPressed: widget.onClose,
              ),
            ],
          ),
        ),

        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 14),
            children: [
              // Context preview (quoted text or clipped formula PNG)
              if (widget.clipImageBytes != null) ...[
                ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: Container(
                    color: const Color(0xFFFAF8F3),
                    constraints: const BoxConstraints(maxHeight: 130),
                    width: double.infinity,
                    child: Image.memory(
                      widget.clipImageBytes!,
                      fit: BoxFit.contain,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
              ],
              if (widget.quotedText != null &&
                  widget.quotedText!.trim().isNotEmpty) ...[
                Container(
                  padding: const EdgeInsets.all(11),
                  decoration: BoxDecoration(
                    color: p.foreground.withValues(
                      alpha: p.isDark ? 0.08 : 0.055,
                    ),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Text(
                    widget.quotedText!.trim(),
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.bodySmall?.copyWith(
                      color: p.foreground,
                      height: 1.45,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
              ],

              // Inline BYOK Settings Card
              if (_showSettings) ...[
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: p.cardStrong.withValues(alpha: 0.72),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'BYOK 模型配置（自带 Key · 零订阅）',
                        style: textTheme.bodySmall?.copyWith(
                          color: p.primary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 8),
                      _glassField(
                        context,
                        controller: _baseUrlCtrl,
                        hint: 'Base URL（如 https://api.deepseek.com/v1）',
                      ),
                      const SizedBox(height: 7),
                      _glassField(
                        context,
                        controller: _apiKeyCtrl,
                        hint: 'API Key（本地 Ollama 可留空）',
                        obscure: true,
                      ),
                      const SizedBox(height: 7),
                      _glassField(
                        context,
                        controller: _modelCtrl,
                        hint: 'Model（如 gemini-2.5-flash / deepseek-chat）',
                      ),
                      const SizedBox(height: 10),
                      Align(
                        alignment: Alignment.centerRight,
                        child: GestureDetector(
                          onTap: _saveSettings,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 7,
                            ),
                            decoration: BoxDecoration(
                              color: p.primary,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              '保存配置',
                              style: textTheme.bodySmall?.copyWith(
                                color: p.primaryForeground,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
              ],

              // Quick Academic Preset Pills
              Wrap(
                spacing: 7,
                runSpacing: 7,
                children: [
                  for (final (label, prompt) in _presets)
                    GestureDetector(
                      onTap: _loading ? null : () => _ask(prompt),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 11,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: p.primary.withValues(
                            alpha: p.isDark ? 0.20 : 0.11,
                          ),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          label,
                          style: textTheme.bodySmall?.copyWith(
                            color: p.primary,
                            fontWeight: FontWeight.w600,
                            fontSize: 11.5,
                          ),
                        ),
                      ),
                    ),
                ],
              ),

              const SizedBox(height: 12),

              if (_error != null)
                Container(
                  padding: const EdgeInsets.all(11),
                  decoration: BoxDecoration(
                    color: p.error.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Text(
                    _error!,
                    style: textTheme.bodySmall?.copyWith(color: p.error),
                  ),
                ),

              if (_answer.isNotEmpty || _loading) ...[
                Container(
                  padding: const EdgeInsets.all(13),
                  decoration: BoxDecoration(
                    color: p.cardStrong.withValues(
                      alpha: p.isDark ? 0.56 : 0.80,
                    ),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SelectableText(
                        _answer.isEmpty ? '正在思考推导中…' : _answer,
                        style: textTheme.bodySmall?.copyWith(
                          color: p.foreground,
                          fontSize: 13,
                          height: 1.6,
                        ),
                      ),
                      if (!_loading && _answer.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            GestureDetector(
                              onTap: () {
                                MacMotion.hapticTick();
                                Clipboard.setData(ClipboardData(text: _answer));
                              },
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 5,
                                ),
                                decoration: BoxDecoration(
                                  color: p.foreground.withValues(alpha: 0.08),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  '复制',
                                  style: textTheme.bodySmall?.copyWith(
                                    fontSize: 11.5,
                                    color: p.foreground,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 7),
                            GestureDetector(
                              onTap: () {
                                MacMotion.hapticImpact();
                                widget.onSaveAsNote(_answer);
                              },
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 11,
                                  vertical: 5,
                                ),
                                decoration: BoxDecoration(
                                  color: p.primary,
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  '存入批注栏',
                                  style: textTheme.bodySmall?.copyWith(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    color: p.primaryForeground,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),

        // Bottom Prompt Bar (rounded tonal pill)
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
          child: Container(
            padding: const EdgeInsets.fromLTRB(13, 5, 6, 5),
            decoration: BoxDecoration(
              color: p.foreground.withValues(alpha: p.isDark ? 0.09 : 0.06),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _questionCtrl,
                    onSubmitted: (v) {
                      final q = v.trim();
                      if (q.isNotEmpty) {
                        _questionCtrl.clear();
                        _ask(q);
                      }
                    },
                    style: textTheme.bodySmall?.copyWith(color: p.foreground),
                    decoration: InputDecoration(
                      isDense: true,
                      border: InputBorder.none,
                      hintText: '追问公式、背景或对比实验...',
                      hintStyle: textTheme.bodySmall,
                    ),
                  ),
                ),
                MacIconButton(
                  icon: Icons.arrow_upward_rounded,
                  tooltip: '发送',
                  active: !_loading,
                  size: 30,
                  iconSize: 16,
                  circular: true,
                  onPressed: _loading
                      ? null
                      : () {
                          final q = _questionCtrl.text.trim();
                          if (q.isNotEmpty) {
                            _questionCtrl.clear();
                            _ask(q);
                          }
                        },
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _glassField(
    BuildContext context, {
    required TextEditingController controller,
    required String hint,
    bool obscure = false,
  }) {
    final p = context.rose;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
      decoration: BoxDecoration(
        color: p.foreground.withValues(alpha: p.isDark ? 0.08 : 0.05),
        borderRadius: BorderRadius.circular(11),
      ),
      child: TextField(
        controller: controller,
        obscureText: obscure,
        style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: p.foreground,
              fontSize: 12,
            ),
        decoration: InputDecoration(
          isDense: true,
          border: InputBorder.none,
          hintText: hint,
          hintStyle: Theme.of(context).textTheme.bodySmall?.copyWith(
                fontSize: 11.5,
              ),
        ),
      ),
    );
  }
}
