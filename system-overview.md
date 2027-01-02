# Kiraatech (كراء تك): Property Management System Overview

> **Who is this for?** Anyone new to the system: a developer, a customer, or an AI assistant such as ChatGPT or Gemini. Read it to understand what exists, then suggest improvements.
>
> **Covers version:** 0.133.0 · **Last updated:** 2027-01-02
>
> **Updates:** revised with every release. The Arabic version, `نظرة-على-النظام.md`, is the reference if the two differ.
>
> It contains no customer data, amounts or keys.

## Contents

1. What it is and who uses it
2. Roles and permissions
3. Screens
4. What is built
5. What is not built yet
6. Architecture and data model
7. Fixed rules and decisions
8. Known limitations
9. Ready-made questions

---

## 1. What it is and who uses it

Kiraatech (كراء تك) is a web system for managing rental property. It runs in the browser and can be installed on a phone as an app. It handles many properties, each with many units, and tracks all money in and out.

- **Market:** Kuwait first. The default currency is the Kuwaiti dinar (three decimals); each client picks its own country and currency in Settings (26 currencies), and the ID number, dialling code, address fields and payment methods follow the country. Commercial rent tax is optional and off by default (`print_cfg.tax`; on the lease, `tax: {r, from}`, with `rent` stored before tax). For Saudi Arabia, Hijri dates appear beside Gregorian ones. The interface is Arabic, right to left.
- **Customers:** an owner managing their own property, or an office managing property for several owners.
- **Business model:** one site shared by many customers, each with an isolated account called an organization. A private edition for customers who want their own site is intended.
- **Current stage:** testing and development. It is not in live use. The brand name is Kiraatech (كراء تك), chosen on 2026-12-24.
- **Main device:** the phone, where most daily work is expected to happen.
- **Positioning:** it does not compete with banks on rent collection. Its strength is combining accounts, leases, maintenance and paperwork the way they are done in Kuwait.

## 2. Roles and permissions

| Role | What they can do |
| --- | --- |
| **Platform owner** | Adds customers, sets trial periods (followed by 7 grace days, then read-only) and the security mode. Cannot see a customer's data without that customer's permission |
| **Manager** | Everything in their organization, including users, settings and deletion |
| **Accountant** | Receipts, payments, leases, tenants, maintenance and statements. Cannot change properties or units. All properties, or only those the manager selects |
| **Maintenance** | Maintenance requests and their vouchers, plus the tenant's name and phone for units with an open request, with no financial data |
| **Guard or collector** | The quick collection screen only: receipts for their assigned properties |
| **Viewer** | Can look but not edit |

- **Support access:** the organization's manager grants it at a level (view, view and edit, full control) for a set period. It expires automatically and can be revoked at any time. Every time the account is opened, it is logged where the customer can see it.
- Permissions are enforced in the database, not only in the screens.
- User management (0.63.0): adding, changing a role, suspending and removing all go through one server path that checks and logs; the browser cannot write to the memberships table. The last manager cannot be removed or demoted.
- Staff scope (0.64.0): all properties or selected ones, enforced by the server on every read and save. Full ID numbers live in a protected table; staff other than managers see the last 4 digits and cannot open contract, ID or signed-document files unless the manager grants it.
- Permission table (0.65.0): per staff member, view, add, edit, cancel and export for each section, plus settings. It starts from the role's defaults, the manager can change it, the server checks it on every request, changes apply at once and are logged. A manager's own permissions cannot be reduced.
- A tenant role is planned but not built.

## 3. Screens

| Screen | Contents |
| --- | --- |
| **Login** | Mobile number or email with a password; password recovery by emailed code |
| **Home** | Key figures (three rows on mobile), a card per property, late tenants, leases ending soon, latest transactions |
| **Property** | Tabs: floors and units, leases, maintenance, accounts, property details. Chalets also get a booking calendar |
| **Unit window** | Property name and unit number at the top, then tenant, lease, arrears and details, with buttons that depend on the unit's status |
| **Tenants and tenant page** | Details, leases and payments, with every action in one place |
| **Leases** | Active, ending within 60 days, in arrears, all |
| **Quick collection** | Find the tenant, collect, issue the receipt |
| **Receipts and expenses** | All transactions, with filters and totals |
| **Maintenance** | Requests, their status, cost and who pays |
| **Statements** | Tenant, unit or property statement for any period, with security deposits in their own section, separate from rent (0.76.0), a review report of documents awaiting signature, and a rent tax report (collected and due) per period |
| **Settings** | Three tabs, each with its own sections. Properties: properties (and Excel files), contract clauses and signing, archive. Users and support: users, support access, about. General (set once at the start): company name and logo, country, currency and tax, printing, number prefixes, backup |
| **First-run setup** | Shown to the manager on first login: company name, country and currency, logo, document number prefixes, then next steps. Can be skipped and reopened from Settings |
| **My account** | Name (Arabic and English) and photo, phone and email, signature and stamp, sounds and quiet hours, font size and page width, password, devices, idle sign-out, activity and login history, data download, account-closure request |
| **Guide and AI assistant** | Built-in help, and an assistant that answers how-to questions |
| **Platform owner dashboard** | Customers, their status, trial periods, the security mode (not disclosed to visitors, 0.59.1), failed-login alerts, the failed-attempts log with the full mobile number (0.55.0), a notification bell, and the editable system description shown under the product name (0.57.0) |

**Unit status colors:** green is rented and paid, red is in arrears, orange is vacant, blue is under maintenance, purple is in a legal dispute.

## 4. What is built

### Properties and units

- Unit status shown in color in every unit picker, with search, and an audited confirmation when saving against an unsuitable unit.
- Nine property types: residential house, apartment building, commercial, mixed use, chalet, farm, industrial or warehouse, workshops, and a compound of several buildings.
- A property and all its units are created in one step from the number of floors and units per floor, with a preview before saving.
- Basements, mezzanines, ground floor and roof; shared, assigned or separately rented parking.
- Nine unit numbering schemes, floor copying and unit merging.
- Split apartments: a parent unit with one electricity meter and one PACI address number, containing sub-units rented separately.
- Electricity and water bills divided among units equally or by percentage.
- Legal dispute tracking per unit: stage, case and next hearing.
- Violations log (0.60.0): every record that breaks its type schema (unknown field, wrong type, out of range, broken link, oversized) is listed for the manager.
- Server-side schema enforcement (0.61.0): the system owner switches each record type between log-only and reject. The server stamps creator and time; a document cannot be marked signed without an uploaded signed copy; a signed contract changes only through an addendum or a new version; a receipt is manager-only after its day.
- Document file safety (0.62.0): only images and PDF; the actual content is checked before display and downloads are forced. The server rejects file content embedded in a record or a path outside the organization's storage, and a property transfer copies only valid storage files.
- Discounts and extra amounts on the contract rent (0.59.0): lines with a description and duration; amount due = contract − discounts + additions; the collector can keep or lift a discount; optional detail on the receipt; change log and contract addendum. Past months never change.
- Ending management of a property and handing it to another company: a check before confirming, a printed handover statement signed by both parties and the owner, an Excel file for that property, and undo by the manager. History and vouchers stay.
- Direct property transfer between two organizations with a single-use code: summary, then accept or reject, with leases and balances copied in one transaction.
- Excel import of properties, tenants and leases, with errors reviewed before saving, and export in the same format (all properties or one). A property that already exists prompts a choice: update it, add a copy with the same name, or add it under a new name (0.70.0).

### Tenants and leases

- New tenant, lease, deposit and first payment on one screen.
- Rent periods: daily, weekly, monthly, quarterly, half-yearly, yearly.
- A lease term list (6 months to 5 years, or custom) fills in the end date, which stays editable (0.85.0).
- Overlapping leases on a unit are blocked. Renewal and move-out are supported.
- "Who pays" on every lease for electricity, water, AC maintenance, general maintenance and shared services. Each is included in the rent, paid by the tenant, or paid by the owner.
- Leases that existed before management was taken over: take-over date, carried arrears, amounts prepaid to the previous manager, and who holds the deposit.
- Due day and grace days (0.83.0): set for the office or per lease. A payment is late only from the day after the last date (due day plus grace), on every screen and in phone notifications (`assets/due.js`, mirrored in database file 055). Balances do not change. A late fee exists but is locked, has no default amount, and only the manager can open it; every switch is audited.
- Move-out rules (0.88.0): manager chooses pro-rated or full last month; an extra month applies when the tenant misses the contract notice day, with a documented waiver. Managers can change or cancel a recorded move-out before settlement.
- Monthly owner statement (0.93.0): per owner and month, due, collected, arrears, expenses, office commission and net, each figure traced to its voucher; an archived copy that only changes through a documented reissue.
- Monthly collection and property reports (0.92.0): due = collected + late + not yet due + post-dated cheques; property income, expenses by class, net and occupancy, each figure traceable to vouchers (`LED.period` and `LED.income` in `assets/ledger.js`).
- Arrears aging and post-dated cheques (0.91.0): aging buckets per tenant and property; cheques are stored on the lease, never count as paid before collection (one receipt per cheque, unique index), bounce with a reason and an optional office fee, replacement linked. Lateness now follows voucher allocation everywhere, including push notifications (file 060, mirrored in `assets/ledger.js`).
- Settlement (0.90.0) can be approved as soon as the move-out is recorded, even for a future date; rent runs to that date.
- Final settlement (0.87.0): rent to eviction, arrears, utility bill, photographed damages and the held deposit, issued as numbered vouchers plus a printable declaration. Manager-only approval through `settle_lease` / `settle_cancel` (file 057); approved settlements are immutable and can only be cancelled with a reason and re-issued.
- Special rent cases (0.84.0): free months and stepped rent (manager only, audited, never changing an installment that is due or partly paid), proration by actual days, payments from the first of the month, and a deposit paid in installments with a status each. The rule lives in `assets/rent.js`, mirrored in database file 056. Existing leases keep their amounts.
- Exit package (0.83.0): move-in handover, move-out receipt with meter differences, electricity and water clearance, and final release, linked to the lease and printed together.
- Scheduled encrypted off-server backups of the whole database and attachments, with retention, alerts, monthly integrity check and in-browser restore test (0.114.0, system owner only).
- Dunning (0.113.0): three editable templates, a printable formal notice that cannot be sent until its text is approved, a late-days counter, a correspondence log and expiring PDF links; nothing is sent automatically (`assets/dun.js`, database file 067, record type `msgs`).
- Keys and asset service dates (0.123.0, database file 073): record type `keys` (copies, holder, hand-over and return log); eviction with unreturned tenant keys warns, needs an explicit confirmation that is audited, and shows in the eviction bundle and final settlement. Assets gain `next` and `every` (months).
- Missing data (0.112.0): owner types (person, company, heirs, agent) with a power-of-attorney expiry alert, optional guarantor per lease, required tenant papers with review states, a gate on new leases with an audited manager override, a "missing data" page, and a payment commitment rating always shown with on-time % and average delay days (`assets/papers.js`, database file 066). The database gate starts in log-only mode. Record types `owners` and `grnt` are added.
- Printed lease.

### Short bookings (chalets)

- Monthly calendar, with weekday, weekend and weekly prices.
- Booking deposit and security deposit, security refund, and cancellation with a partial refund.
- State-owned chalets (0.81.0, Kuwait): each chalet records whether it is private or state-owned. Booking or leasing a state-owned one shows a warning that does not block, and the decision to continue is stored with name and time. An optional licence expiry date gives a renewal reminder (0.82.0).
- Double booking of a night is blocked. A booking confirmation can be printed or sent by WhatsApp.

### Money

- Quick collection: pick unpaid rent months in order or enter any amount (spread over oldest due rent, then extra charges, previewed line by line); a separate "other collections" list covers deposit and extra charges with optional partial amounts; one button issues a separate receipt per item; "add charge" records an extra amount due with a reason; months that differ from the current rent show why; every operation is confirmed first.
- Receipt and payment vouchers numbered by year. A voucher is never deleted: it is voided with a written reason and stays on record.
- Arrears and prepaid balances are calculated automatically.
- Receipts can be printed or sent by WhatsApp, and handwritten receipts can be photographed.
- Statements show the balance in figures and in words.
- Review report: counts and lists contracts and payment vouchers that are past their signing deadline, by property.
- The same payment cannot be recorded twice from two devices, and voucher and lease numbers cannot repeat: the database issues them at save time, and a voided number is never reused (0.66.0).
- If a colleague saved a record after you opened it, your save is refused instead of overwriting theirs: you see who changed it and when, then load the latest version or discard your edit (0.67.0).
- A property, unit or tenant entered by mistake that already has leases or payments can be force-archived by the manager only, with a written reason. It leaves all lists and totals together with its leases and vouchers, nothing is deleted, and restoring brings everything back as it was. Every archive and restore is kept in an audit log (0.68.0, file 048).
- Duplicate prevention: entering a tenant or property that resembles an existing one shows the existing record, to use it or to create anyway with a written reason. Only the manager can merge duplicates, after a preview: leases and vouchers move to the kept record with their numbers unchanged, the extra one is archived, and the merge can be undone (0.69.0, file 049).
- Unusual amount: an amount far from the organization's own usual figures (such as a rent of 0.002) prompts a question before saving, without blocking it. Choosing to save anyway records who did it, the amount and the usual figure in the audit log (0.71.0).
- Missing field: when a save is refused, the screen and the cursor move to that field, with a red border and a message under it, in every form.

### Maintenance

- Requests for a unit or a whole property, with status, category, contractor and cost.
- Priority, target date, assigned staff member, before and after photos, overdue alerts, and a mark on requests closed without an after photo.
- A payment voucher is created on completion. The cost is charged to the tenant, after approval, if the lease says so.
- Assets per property (lifts, AC units and so on) and maintenance contracts with office-defined types: vendor, value, term, included visits, pre-expiry alert, and renewals that keep earlier periods.
- Contract expense is a payment voucher on the day it is paid (once or in instalments that cannot repeat). A contract over the approval limit is approved once as a whole. Maintenance staff see contracts without their value.

### Tables and printing

- Tenants and leases are filtered by property with compact one-line chips (name and count, 0.75.0): at most two rows, with a “More” button for the rest.
- Every table has search, filter, sorting, column selection, Excel export and printing. All long lists, including documents, maintenance and statements, are shown in pages (0.72.0, 0.74.0), while search and export cover all results. Transaction totals follow the search and filters: “total of results” plus a separate “total of this page” (0.73.0), and a list with no matches shows “no results” with a “clear filters” button. On a phone, rows become cards.
- One print engine for leases, receipts and vouchers, bookings, statements and tables, on A4, A5 and thermal paper.
- A settings page with live preview: three panels (Elements, Page, All sizes) with portrait and landscape buttons, separate fonts per paper size, dimensions, ready presets, and settings transfer by file.
- Every element of the printed page (header, body, footer, and what is inside them) is picked from one list or tapped in the preview, with all its controls in one place. Elements can be dragged, per paper size.
- Users can add their own elements: text, image, or a Gregorian or Hijri date, in the header, body, or footer. Text can include automatic values (current user, tenant, property, dates).
- Alignment and equal spacing for several elements, snap lines while dragging, undo and redo, ready header layouts, copying a layout to the other paper sizes, a logo of any aspect ratio, the logo as a watermark, eight separator line styles with color and thickness, and moving or copying any element (barcode, QR, logo, number, and so on) between header, body, and footer.
- Recorded documents carry a barcode, QR, verification code and reprint counter, plus a PDF copy with stamp and signature. "Share PDF" (0.101.0) builds the same pages into a PDF file for vouchers, booking confirmations and statements: phone share sheet, or download on desktop.
- The signature and personal stamp a user saves in My account are printed at their real size (mm) on the receipts, vouchers and bookings that user recorded, plus an optional dated status stamp ("paid") on vouchers that are not cancelled. Stamps come from an uploaded image or a built-in stamp maker, in common stamp sizes or a custom one.

### Platform and security

- Full isolation between customers' data, and an audit log of every addition, change and deletion.
- Passwords are stored keyed by a server-only secret (`app_config.pw_key`, file 032), so guessing against the public auth endpoint fails and every login goes through the lockout. Never change or delete that key: nobody could log in without it.
- Temporary lockout after failed logins, new-device alerts ("not me" ends that device), and a device list with sign-out of selected devices, refused by the database at once.
- Work continues offline, and changes are sent automatically once the connection returns.
- Expired lease with the tenant still in the unit (0.80.0): a state of its own, rent keeps accruing monthly until the lease is renewed or the unit is handed over, and the unit cannot be let to anyone else before that.
- A success message names what was saved and appears only once it has reached the database, a confirmation window names the record before every delete or archive, and repeated presses never save twice (0.77.0).
- Every date shows as day-month-year, long tenant lists are searchable, list options never repeat, the unit list follows the chosen property, page motion is 150 ms and off when the device asks for reduced motion, and nothing sits under the chat button on phones (0.78.0).
- Search in every list is a single icon that opens a floating field and keeps showing the active term; on phones the property picker is one dropdown (0.78.2).
- Interactive first-run setup for a new client, and a short setup guide (`دليل-التشغيل.md`).
- Downloadable and restorable backup, and demo data with an example of every property type.
- Two display modes (classic tables, infographic cards) and 11 color themes.

### Meaning colors (0.103.0)
Cards and table figures are colored by meaning (paid green, due orange, overdue red, deposit blue, balance navy, zero grey) in light and dark themes. Printouts stay white. The tenant statement also shows overdue-as-of-today next to the balance (0.105.0).

### Waiting on whom (0.104.0)
On phones, a record blocked on someone else shows a line naming who acts next. Lists show "awaiting voucher" and "awaiting settlement approval" statuses, both filterable.

### Unavailable buttons (0.102.0)
A button blocked by permission or record state is dimmed on desktop (clicking it states the reason) and hidden on phones (up to 900px). Buttons that make no sense for the record are hidden on both. The database still enforces the rules.

### Phone back button (0.101.1)

- On phones the device back button closes the topmost open layer first, then goes back a page, and asks before discarding unsaved typing.
- Colour is used only where it tells states apart, in light tints; floors and property rows alternate.
- Per-property colour (18 choices since 0.129.0) and logo; the logo shows large in window headers and property cards, and the property colour is not shown inside windows (0.127.0).
- Unit cards (0.128.4): card size stays fixed and the text shrinks to fit; at the smallest size the long holdover status is shortened and a long tenant name is ellipsized.
- Back between chained windows (0.126.0): after moving from a unit (or booking and similar) card to another window or page, the desktop Back button or the phone back button reopens that card. The desktop Back button sits at the far left of the window header, just right of the property logo when there is one (0.128.2).

### Vendors and expense approval (0.99.0)

- One vendors/contractors registry used by expenses and maintenance requests, with duplicate merge and linking of old free-text names without rewriting records.
- An approval limit set by the management account owner (one manager; only the owner can transfer ownership). Expenses above it become separate requests that enter no statement until approved; nobody approves their own request; same-vendor same-day splitting is counted; every decision is audit-logged. Enforced in the database.
- A deposit or down-payment refund within what was actually collected needs no approval. Any excess over it is warned about before saving, written to the audit log, and above the approval limit needs an approval request.

## 5. What is not built yet

Status: 🟠 **Partly built** · 🔴 **Not built** · 🟣 **Postponed**

| Topic | Status | What it means |
| --- | --- | --- |
| **Signed documents** | 🟠 **Partly built** | Built in 0.14.0: documents page, statuses, upload and lock of signed copies, custody log, alerts, no hard delete. Remaining: electronic signature and a public verification page for the QR code |
| **Full lease clauses** | 🔴 **Not built** | The complete text of the original paper lease, editable by each office |
| **Move-out and handover forms** | 🟢 **Built** | In 0.31.0 and 0.83.0. Remaining: deposit settlement |
| **Notices and claims** | 🟡 **Partly built** (0.113.0) | Reminder, claim and payment warning are built; lawyer's letters are not |
| **Transferring a property between management companies** | 🟢 **Built** | In 0.16.0, 0.17.0 and 0.49.0: ending management, handover statement, Excel file, taking over existing leases, direct transfer by code, a new lease that replaces and links to the old one, and printed notices to tenants |
| **Reports** | 🟢 **Built** | Arrears aging (0.91.0), monthly collection report and property report (0.92.0), owner statement with office commission (0.93.0) |
| **Checks** | 🟢 **Built** | Post-dated and returned checks with due alerts (0.91.0) |
| **Workers and guards** | 🔴 **Not built** | Records, residency permits, salaries, advances and petty cash |
| **Annual maintenance contracts** | 🔴 **Not built** | Elevators, AC and others, with renewal alerts |
| **Suppliers, assets and keys** | 🟢 **Built** | Supplier register (0.97.0), assets and maintenance contracts (0.111.0), asset service dates and key register (0.123.0) |
| **Expense approval** | 🔴 **Not built** | Manager or owner approval above a set limit |
| **Multiple owners** | 🔴 **Not built** | Ownership shares and distribution of net income |
| **Fine-grained permissions** | 🔴 **Not built** | Choosing each operation per role, beyond the ready-made roles |
| **Subscriptions** | 🟠 **Partly built** | Trial period, account status, plans with limits and change requests (0.130.0). Remaining: overdue escalation and in-system payment |
| **AI assistant on customer data** | 🟣 **Postponed** | Today it only answers how-to questions, not questions about a customer's data |
| **Google sign-in** | 🟠 **Partly built** | The button exists and is awaiting activation |
| **Tenant portal and owner portal** | 🟣 **Postponed** | A separate login for each |
| **SMS, phone notifications and online payment** | 🟣 **Postponed** | Anything with fees waits until live use brings in income |
| **Seasonal chalet prices** | 🟣 **Postponed** | Special prices for holidays and seasons |

## 6. Architecture and data model

### Components

- **Front end:** plain HTML, CSS and JavaScript, with no framework and no build step. All logic is in `assets/app.js`, styling in `assets/app.css`, and settings in `config.js`.
- **Hosting:** static files on GitHub Pages.
- **Database:** Supabase (PostgreSQL), with customers isolated by row-level security (RLS).
- **Server side:** one edge function, `accounts`, for account management and login, plus database functions for anything that must be controlled centrally.
- **AI assistant:** a chat bubble that sends questions to an n8n workflow. Its knowledge source is `دليل-المساعد.md` (Arabic).
- **Sync:** a local copy on each device (separate per user, removed at logout unless it holds unsent edits) gives instant display and offline work, with a refresh every minute that fetches only what changed.

### Main tables

- `organizations`; `profiles` for users; `memberships` for each user's role and assigned properties in each organization.
- `support_grants`, `audit_log`, `login_attempts`, and `plans` and `subscriptions`.
- `private.platform_team` and `private.platform_audit` (append-only, 0.133.0): platform staff roles (owner, manager, ad reviewer, content editor, metrics viewer), separate from client roles. Permissions are enforced in the database by `private.platform_can`; client accounts, subscriptions and security stay owner-only.
- `records` holds all property data. Each row has the organization, record type, id, property and a JSON body.

### Record types in `records`

| Type | What it is | Main contents |
| --- | --- | --- |
| `props` | Property | Name, type, address, owner, buildings, numbering scheme, default cost split, handover details |
| `units` | Unit | Property, number, floor, type, rent, details, parent unit, dispute |
| `tenants` | Tenant or guest | Name, individual or company, phone, identity details |
| `leases` | Lease or booking | Unit, tenant, start and end, rent period and amount, deposit, cost split, extra charges, take-over date and carried amounts |
| `docs` | Document | Status, print count, signed files (private storage), custody, audit log |
| `txns` | Receipt or payment voucher | Number, date, amount, category, payment method, lease, void status |
| `maint` | Maintenance request | Property, unit, category, status, cost, who pays |

### Relationships

An organization has properties, and a property has units. A lease links a unit to a tenant for a period. A voucher links to a lease, a unit or a property. A maintenance request links to a unit or the whole property.

**Arrears:** lease payments due since the start, plus approved extra charges, minus receipts for rent and extra charges linked to the lease.

## 7. Fixed rules and decisions

Every suggestion should respect these rules:

1. **Arabic first:** all screens, files and tables run right to left.
2. **Phone first:** every screen is designed and checked on a phone.
3. **Save space:** no wasted vertical space, main buttons in the bottom bar, long sections split into tabs.
4. **One look:** rectangular buttons 40 pixels high. Status is a colored dot with bold text, never a pill-shaped badge.
5. **Clarity:** explanatory text is at least 14 pixels, in strong colors, never faded.
6. **Fils** (the decimals) appear in smaller type everywhere.
7. **A unit is always identified** in the same order: tenant, property, unit.
8. **Financial transactions are never deleted,** only voided with a written reason.
9. **Customer privacy:** the platform owner sees a customer's detailed data only with permission.
10. **Free first:** anything with fees waits until after live launch.
11. **Every new feature** is added to the demo data and the assistant's guide in the same release.
12. **Every database change** is a numbered file, also included in the single setup file `supabase/setup.sql`.

## 8. Known limitations

- The unusual-amount warning does not cover Excel import yet (0.71.0).
- Force archive and its restore need an internet connection. Records on a property handed over to another manager cannot be force-archived (0.68.0).
- Merging and undoing a merge need an internet connection. A property handed over to another manager cannot be merged, nor can records whose merge would put two overlapping leases on one unit. Excel import never changes a registered lease (0.70.0).
- Documents are not covered by concurrent-edit protection (0.67.0). Conflicting edits are never merged automatically, even on different fields; the second user re-enters the change on the latest version.
- A number taken while offline is provisional and may change once the connection returns (0.66.0).
- File storage is private and accepts only images, PDF and fonts (5 MB), trusting the type declared at upload. The actual content is checked by the app on upload, display and transfer. There is no virus scanning.
- Device notifications (web push, 0.51.0) cover late rent, ending leases and new maintenance requests, plus failed-login alerts for the platform owner (0.53.0, file 033: every attempt, on lockout, daily summary or off), as one notification per number with a running attempt count (0.57.2, file 037). They need database file 031 and the `push` function, and the daily one was confirmed on an Android phone. iPhone is not yet tested.
- Printing has been tested on Chrome only, not yet on Safari or a physical thermal printer.
- All front-end logic is in one large file.

## 9. Ready-made questions

Attach this file or paste its text, then copy the question you need.

### General instructions to put before any question

> Read the whole file first. Do not suggest anything already built in section 4, and follow the rules in section 7. Rely on what the file says, and ask me if you need something that is missing. Number your suggestions. For each one, give the benefit, who it helps, the difficulty (easy, medium, hard) and whether it involves fees.

### For ChatGPT, Gemini or any AI assistant

1. What are the 10 most important features missing for a property management office in Kuwait? Rank them.
2. Rank the items in section 5 by what must be built before the first paying customer, and explain why.
3. Compare this system with well-known property management systems in the Gulf and worldwide. What do they have that this lacks, and what sets this one apart? Cite your sources.
4. Which real-life rental situations might the system not cover?
5. How can management of a property move from one company to another without losing the history of leases and transactions?

### For a developer

1. What are the biggest technical risks in this design as customers and data grow, and what is the smallest change that addresses each?
2. Is storing records as JSON in one table suitable for the planned reports? What is the alternative, and how would we move to it safely?
3. Is it worth merging two edits to different fields of one record automatically, and what are the risks?
4. How can the large front-end file be split in stages without stopping development?
5. Which automated tests would you write first, and in what order?

### For a customer: an owner or an office

1. What do you need every day that is missing here?
2. Which document or statement do you prepare by hand today and want the system to produce?
3. Which step in collection or maintenance takes you the longest?
4. What would stop you from moving your data to a system like this?
5. Who works with you, and what should each of them not see?

## 0.31.0 notes
- Paper forms (`assets/forms.js`): eviction undertakings, unit handover, receipt-book pledge, lawyer and complaint letters, stored as documents with fixed text. Signed-document upload identifies the document by its QR code where the browser supports BarcodeDetector.

## 0.29.0 notes
- Unsigned-document alerts split by contracts and payment vouchers, with a per-organization delay (`print_cfg.sig`).

## 0.28.0 notes
- Lease prints as the traditional paper contract (16 editable clauses per organization, `print_cfg.clauses`; signed leases keep their clause text in the document snapshot).
- Receipts and payment vouchers use receipt-book wording; optional two copies on one A4 sheet.

**0.41.0 paper documents:** replace a signed copy by creating a new version (old one kept), "needs re-signing" state (`d.redo`), side-by-side compare with the system original, zip download of tenant/property attachments (client-side), role limits on uploads (`canDocOn`), lazy migration of legacy base64 receipt photos to storage. No schema change.

**0.123.1 side card:** on desktop the unit card and similar side cards open 720px wide (resizable by dragging the edge, size saved per device); full screen on phones.
