/// آیکون و رنگ هر مفهوم — یک جا، تا همه جای برنامه یکسان بماند.
library;

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../core/actions.dart';
import '../core/business.dart';
import 'theme.dart';

extension EventVisual on EventKind {
  IconData get icon => switch (this) {
    EventKind.sale => LucideIcons.shoppingBasket,
    EventKind.service => LucideIcons.wrench,
    EventKind.purchase => LucideIcons.package,
    EventKind.produce => LucideIcons.factory,
    EventKind.receive => LucideIcons.banknoteArrowDown,
    EventKind.pay => LucideIcons.banknoteArrowUp,
    EventKind.expense => LucideIcons.receipt,
  };

  Color get color => switch (this) {
    EventKind.sale => C.green,
    EventKind.service => C.teal,
    EventKind.purchase => C.orange,
    EventKind.produce => C.brown,
    EventKind.receive => C.blue,
    EventKind.pay => C.indigo,
    EventKind.expense => C.pink,
  };
}

extension KindVisual on BusinessKind {
  IconData get icon => switch (this) {
    BusinessKind.retail => LucideIcons.store,
    BusinessKind.wholesale => LucideIcons.truck,
    BusinessKind.services => LucideIcons.wrench,
    BusinessKind.production => LucideIcons.factory,
    BusinessKind.other => LucideIcons.layers,
  };

  Color get color => switch (this) {
    BusinessKind.retail => C.blue,
    BusinessKind.wholesale => C.orange,
    BusinessKind.services => C.teal,
    BusinessKind.production => C.brown,
    BusinessKind.other => C.gray,
  };
}

/// قابلیت‌ها در سه گروه نشان داده می‌شوند.
const workCaps = [
  Capability.inventory,
  Capability.services,
  Capability.production,
];
const moneyCaps = [Capability.credit, Capability.cheques];
const stockCaps = [
  Capability.barcode,
  Capability.expiry,
  Capability.multiLocation,
];

bool needsStock(Set<Capability> caps) =>
    caps.contains(Capability.inventory) || caps.contains(Capability.production);

bool hasCoreWork(Set<Capability> caps) => workCaps.any(caps.contains);

/// اگر انبار خاموش شد، قابلیت‌های وابسته به انبار هم خاموش شوند.
Set<Capability> normalizeCaps(Set<Capability> caps) =>
    needsStock(caps) ? caps : caps.difference(stockCaps.toSet());
