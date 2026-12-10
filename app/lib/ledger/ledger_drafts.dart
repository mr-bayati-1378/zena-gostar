part of 'ledger.dart';

/// پیش‌نویس یا پیش‌فاکتور ذخیره‌شده (از کاربر، دستیار هوشمند یا OCR).
class SavedDraft {
  const SavedDraft(
    this.id,
    this.kind,
    this.title,
    this.source,
    this.status,
    this.updatedAt,
    this.eventId,
  );
  final String id;
  final LedgerKind kind;
  final String? title;
  final DraftSource source;

  /// open | posted | cancelled
  final String status;
  final DateTime updatedAt;
  final String? eventId;
}

/// پیش‌نویس‌ها اثر حسابداری ندارند و ویرایش‌پذیرند؛ فقط [postSavedDraft]
/// آن‌ها را (بعد از تأیید کاربر) به رویداد قطعی تبدیل می‌کند.
extension LedgerDrafts on Ledger {
  /// ذخیره پیش‌نویس تازه، یا به‌روزرسانی پیش‌نویس باز [id].
  String saveDraft(EventDraft draft, {String? id, String? title}) {
    final body = jsonEncode(draftToJson(draft));
    final now = Ledger._ts(_clock());
    if (id != null) {
      _openDraft(id);
      db.execute(
        'UPDATE saved_drafts SET kind = ?, title = ?, body = ?, updated_at = ? WHERE id = ?',
        [draft.kind.name, title, body, now, id],
      );
      _audit('update', 'draft', id, {'kind': draft.kind.name});
      return id;
    }
    final newId = Ledger._uuid();
    db.execute(
      'INSERT INTO saved_drafts (id, kind, title, body, source, created_at, updated_at, device_id) '
      'VALUES (?,?,?,?,?,?,?,?)',
      [
        newId,
        draft.kind.name,
        title,
        body,
        draft.source.name,
        now,
        now,
        deviceId,
      ],
    );
    _audit('create', 'draft', newId, {
      'kind': draft.kind.name,
      'source': draft.source.name,
    });
    return newId;
  }

  EventDraft loadDraft(String id) {
    final r = db.select('SELECT body FROM saved_drafts WHERE id = ?', [id]);
    if (r.isEmpty) throw const LedgerException('پیش‌نویس پیدا نشد.');
    return draftFromJson(
      jsonDecode(r.first['body'] as String) as Map<String, Object?>,
    );
  }

  List<SavedDraft> drafts({String status = 'open'}) => [
    for (final r in db.select(
      'SELECT * FROM saved_drafts WHERE status = ? ORDER BY updated_at DESC',
      [status],
    ))
      SavedDraft(
        r['id'] as String,
        LedgerKind.values.byName(r['kind'] as String),
        r['title'] as String?,
        DraftSource.values.byName(r['source'] as String),
        r['status'] as String,
        DateTime.parse(r['updated_at'] as String),
        r['event_id'] as String?,
      ),
  ];

  void cancelDraft(String id) {
    _openDraft(id);
    db.execute(
      "UPDATE saved_drafts SET status = 'cancelled', updated_at = ? WHERE id = ?",
      [Ledger._ts(_clock()), id],
    );
    _audit('cancel', 'draft', id, {});
  }

  /// تأیید پیش‌نویس: ثبت قطعی و علامت‌گذاری پیش‌نویس، در یک تراکنش.
  PostedEvent postSavedDraft(String id) {
    _openDraft(id);
    final draft = loadDraft(id);
    return _tx(() {
      final e = _write(_build(draft));
      db.execute(
        "UPDATE saved_drafts SET status = 'posted', event_id = ?, updated_at = ? WHERE id = ?",
        [e.id, Ledger._ts(_clock()), id],
      );
      return e;
    });
  }

  void _openDraft(String id) {
    final r = db.select('SELECT status FROM saved_drafts WHERE id = ?', [id]);
    if (r.isEmpty) throw const LedgerException('پیش‌نویس پیدا نشد.');
    if (r.first['status'] != 'open') {
      throw const LedgerException('این پیش‌نویس دیگر باز نیست.');
    }
  }
}
