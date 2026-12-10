/// دستیار: «بگو چه شد» ← فرم پرشده ← کاربر نگاه می‌کند و تأیید می‌کند.
/// سؤال هم می‌شود پرسید؛ جواب از عددهایی است که خود برنامه حساب کرده.
library;

import 'dart:io';

import 'package:image_picker/image_picker.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../assistant/assistant.dart';
import '../ledger/drafts.dart';
import 'event_flow.dart';
import 'sync_screen.dart';
import 'theme.dart';
import 'widgets.dart';

const _examples = [
  '۳ کیلو برنج نقد فروختم',
  '۵۰۰ هزار تومان از آقای رضایی گرفتم',
  '۲۰۰ هزار تومان کرایه دادم',
  'این ماه چقدر سود کردم؟',
];

void _openDraft(
  BuildContext context,
  AssistantIntent intent,
  DraftSource source,
) {
  final app = AppScope.of(context);
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => EventFlow(
        kind: intent.ledgerKind,
        prefill: prefillFromIntent(
          intent,
          app.ledger,
          app.profile!.unit,
          source: source,
        ),
      ),
    ),
  );
}

/// عکس فاکتور ← پیش‌نویس. اگر دستیار در دسترس نباشد توضیح می‌دهد.
Future<void> startInvoicePhoto(BuildContext context) async {
  final app = AppScope.of(context);
  final assistant = app.assistant;
  if (assistant == null) {
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => const AssistantScreen()));
    return;
  }
  var source = ImageSource.gallery;
  if (Platform.isAndroid || Platform.isIOS) {
    final picked = await showModalBottomSheet<ImageSource>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListRow(
              title: 'عکس بگیر',
              leading: const IconBadge(LucideIcons.camera, C.tint),
              onTap: () => Navigator.of(c).pop(ImageSource.camera),
            ),
            ListRow(
              title: 'از عکس‌های گوشی',
              leading: const IconBadge(LucideIcons.image, C.gray),
              onTap: () => Navigator.of(c).pop(ImageSource.gallery),
            ),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
    if (picked == null) return;
    source = picked;
  }
  final XFile? file;
  try {
    file = await ImagePicker().pickImage(
      source: source,
      maxWidth: 2000,
      maxHeight: 2000,
      imageQuality: 85,
    );
  } on Exception catch (e) {
    if (context.mounted) showNote(context, 'عکس باز نشد: $e');
    return;
  }
  if (file == null || !context.mounted) return;
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => PopScope(
      canPop: false,
      child: AlertDialog(
        content: Row(
          children: [
            const SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2.5),
            ),
            const SizedBox(width: 16),
            Expanded(child: Text('دارم فاکتور را می‌خوانم…', style: T.body)),
          ],
        ),
      ),
    ),
  );
  try {
    final intent = await assistant.invoicePhoto(
      await file.readAsBytes(),
      file.name,
      assistantContext(app.ledger, app.profile!),
    );
    if (!context.mounted) return;
    Navigator.of(context).pop(); // پنجره انتظار
    if (intent.isEvent) {
      _openDraft(context, intent, DraftSource.ocr);
    } else {
      showNote(context, intent.answer ?? 'از این عکس چیزی نفهمیدم.');
    }
  } on AssistantException catch (e) {
    if (!context.mounted) return;
    Navigator.of(context).pop();
    showNote(context, e.message);
  }
}

class AssistantScreen extends StatefulWidget {
  const AssistantScreen({super.key});

  @override
  State<AssistantScreen> createState() => _AssistantScreenState();
}

class _AssistantScreenState extends State<AssistantScreen> {
  final _text = TextEditingController();
  bool _busy = false;
  String? _answer, _error;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final app = AppScope.of(context);
    final assistant = app.assistant;
    final text = _text.text.trim();
    if (assistant == null || text.isEmpty) return;
    setState(() {
      _busy = true;
      _answer = null;
      _error = null;
    });
    try {
      final intent = await assistant.ask(
        text,
        assistantContext(app.ledger, app.profile!),
      );
      if (!mounted) return;
      if (intent.isEvent) {
        _openDraft(context, intent, DraftSource.ai);
      } else {
        setState(() => _answer = intent.answer ?? 'نفهمیدم. یک جور دیگر بگو.');
      }
    } on AssistantException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final on = app.assistant != null;
    return Scaffold(
      appBar: const PageBar(),
      body: PageColumn(
        children: [
          const LargeTitle(
            'دستیار',
            subtitle: 'بگو چه شد؛ فرم را برایت پر می‌کنم و تو تأیید می‌کنی.',
          ),
          if (!on)
            Group(
              footer:
                  'دستیار روی سرور خودمان کار می‌کند و اینترنت می‌خواهد. '
                  'بقیه برنامه بدون اینترنت هم کار می‌کند.',
              children: [
                ListRow(
                  title: 'اول همگام‌سازی را روشن کن',
                  subtitle: 'دستیار از همان سرور استفاده می‌کند',
                  leading: const IconBadge(LucideIcons.cloudOff, C.gray),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(builder: (_) => const SyncScreen()),
                  ),
                ),
              ],
            )
          else ...[
            Group(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 6,
                  ),
                  child: TextField(
                    controller: _text,
                    style: T.body,
                    minLines: 3,
                    maxLines: 6,
                    maxLength: 500,
                    autofocus: true,
                    textInputAction: TextInputAction.newline,
                    onChanged: (_) => setState(() => _error = null),
                    decoration: const InputDecoration(
                      hintText: 'مثلاً: دو کیسه برنج به علی نسیه فروختم',
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      filled: false,
                      counterText: '',
                    ),
                  ),
                ),
              ],
            ),
            if (_error != null) ErrorNote(_error!),
            if (_answer != null)
              Group(
                header: 'جواب',
                footer: 'عددها را خود برنامه از دفترت حساب کرده است.',
                children: [
                  ListRow(
                    title: _answer!,
                    leading: const IconBadge(LucideIcons.sparkles, C.tint),
                  ),
                ],
              ),
            Group(
              header: 'نمونه',
              children: [
                for (final e in _examples)
                  ListRow(
                    title: e,
                    showChevron: false,
                    onTap: () => setState(() {
                      _text.text = e;
                      _error = null;
                    }),
                  ),
              ],
            ),
            Group(
              children: [
                ListRow(
                  title: 'ثبت با عکس فاکتور',
                  leading: const IconBadge(LucideIcons.camera, C.gray),
                  onTap: () => startInvoicePhoto(context),
                ),
              ],
            ),
          ],
        ],
      ),
      bottomNavigationBar: on
          ? BottomAction(
              child: PrimaryButton(
                label: _busy ? 'دستیار دارد فکر می‌کند…' : 'بفرست',
                icon: _busy ? null : LucideIcons.send,
                onPressed: _busy || _text.text.trim().isEmpty ? null : _send,
              ),
            )
          : null,
    );
  }
}
