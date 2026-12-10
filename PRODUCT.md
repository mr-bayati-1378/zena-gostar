# Product

<!-- impeccable:product-schema 1 -->

## Platform

Cross-platform native (Flutter): Windows desktop as the main workstation, plus Android/iOS phones for checking and managing on the go. **One custom design language on every device**, confirmed by the user: the same person sees the same product on PC and phone, and only the layout reflows by screen size. It does not imitate each OS.

## Stack
Flutter client with local SQLite (offline-first); own server (FastAPI + PostgreSQL) for sync between devices and a self-hosted open-weights LLM. No paid external AI APIs. See CLAUDE.md.

## Users
Iranian small and medium business owners and their staff: shopkeepers, wholesalers/distributors, service providers, small workshops and producers. Any tech level. The bar is "a child could use it". They are usually not accountants. They run the business from a PC at the counter or office (like Sepidar), and check and manage it from a phone.

## Product Purpose
Bookkeeping and inventory without needing to know accounting. The user records what happened in everyday words ("I bought", "I sold", "I got paid", "I paid"), by form, photo of an invoice, or (later) by talking to an AI agent. The system handles stock, double-entry ledger, and balances behind the scenes. Success: an owner who never used accounting software keeps correct books and stock every day.

## Positioning
The product shapes itself around each business's actual process. Setup is an interview about how the person works: do they keep stock, sell on credit, take cheques, track expiry, produce goods. The answers switch the system's parts on or off and set its vocabulary, so nobody sees screens they don't need. Four presets (retail, wholesale/distribution, services, production/workshop) pre-answer the interview. For any other business, the AI (server-side) runs the same interview conversationally and fills the same answer schema. The business's configuration belongs to the business, not the device: a second device joins and gets an identical setup.

## Operating Context
- Counter PC, often weak hardware; phones of any class.
- Iran: Jalali calendar, toman/rial, cheques, credit (nesyeh), unreliable internet → everything except the AI works offline and syncs later.
- Paper invoices are common → photo of invoice → draft → confirm → stock updates.

## Capabilities and Constraints
- AI never produces final numbers; it drafts, the user confirms, a deterministic engine posts.
- Every important action: draft → preview → confirm → undoable.
- Posted records are immutable; corrections are reversing entries.
- Money is Decimal, stored in rial, shown as toman or rial per setting.
- Scope now: accounting + inventory. Later: cheques, payroll, tax (Moadian), migration.

## Brand Commitments
- Name: Zena Gostar (written in Latin; avoid the Persian spelling "زنا").
- Font: Vazirmatn on every platform (bundled).
- Icons: Lucide.
- Must not look AI-generated or templated (explicit user requirement).
- Persian, RTL, simple everyday language, no accounting jargon in the default view.

## Evidence on Hand
README.jpeg (full product map). No real customers, testimonials, or metrics yet. Do not fabricate any.

## Product Principles
1. Everyday words, not accounting terms; the ledger stays out of sight unless you are an accountant.
2. Show only what this business uses; nothing extra on screen.
3. Nothing important happens without a confirm, and everything can be undone.
4. Works offline on weak hardware; sync is invisible.
5. One business, one setup: the same on every device.

## Accessibility & Inclusion
Low-literacy and low-tech users: large tap targets (≥56), short labels, icon + word together (never icon alone), high contrast, scalable text.
