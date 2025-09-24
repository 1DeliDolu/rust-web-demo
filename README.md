Fertig — hier ist eine moderne, deutsche Version der Projektbeschreibung für das Rust + Next.js E‑Commerce Template.

Inhalt: Architektur (modularer Monolith), Technologieempfehlung (Axum + Next.js + MySQL), ERD & DDL, RBAC, API‑Skizzen, Workflows, Docker Compose, CI/CD, Tests und kleine Code‑Beispiele.

---

## 1) Ziele & MVP

Ziel: Schnell ein MVP aufsetzen für einen mehrkategorigen Online‑Shop mit klaren Grenzen für Auth, Katalog, Warenkorb, Checkout und einer Basis für Integrationen.

MVP‑Umfang:

- Katalog: Kategorienbaum, Produkte & Varianten, Bilder, Basis‑Suche
- Warenkorb & Checkout: Guest/Logged‑In Cart, Adressen, Order‑Erzeugung (Payment‑Mock)
- Rollen & Berechtigungen: `kunde`, `calisan`, `admin` (RBAC)
- Admin/Operator UI: Produkt‑, Lager‑ und Bestellverwaltung
- Connector‑Basis: Import/Export‑Jobs (Feed/API) für Marktplätze

Ausbauphasen: Coupons & Rabatte, Retouren, Versand‑Integrationen, mehrsprachig/mehrwährungsfähig, erweiterte Suche (Meili/ES).

---

## 2) Technologie‑Stack (Kurz)

- **Backend (Rust):** `axum`, `tokio`, `sqlx` (MySQL), `serde`, `tracing`, `jsonwebtoken`, `argon2`, `uuid`, `dotenvy`
- **Frontend (TS):** Next.js (App Router), React, TanStack Query, Zod, React Hook Form, Tailwind, shadcn/ui
- **DB:** MySQL 8 (InnoDB), UUIDs als `BINARY(16)` (App‑seitig Uuid ↔ bytes)
- **Jobs/Queue (optional):** Redis + Background Worker
- **CI/Deploy:** Docker Compose lokal, GitHub Actions für CI

Architektur: modularer Monolith — Domänen klar trennen, aber erstmal in einem Repo halten.

---

## 3) Domänen & Module (Übersicht)

- Identity & RBAC: Users, Rollen, JWT, Passwortschutz
- Catalog: Kategorien, Produkte, Varianten, Bilder, Attribute, Zuordnungen
- Cart & Checkout: Carts, CartItems, Orders, OrderItems, Payments (Mock)
- Fulfillment: Inventar, Shipments, Status‑Transitions
- Integrations: Connectors & ConnectorJobs (Import/Export)

---

## 4) Rollen & Berechtigungen (RBAC)

Standardrollen:

- **kunde** — Browsen, Warenkorb, Orders
- **calisan** — Produkte, Stock, Orders verwalten
- **admin** — volle Rechte, User & Einstellungen

Beispielrechte:

- `catalog:read` — public
- `cart:write`, `order:write` — kunde
- `product:write`, `stock:write`, `order:update` — calisan, admin

Implementation: JWT mit `role` claim oder feinere `permissions` claims.

---

## 5) Datenmodell (Kurz‑ERD)

Wesentliche Tabellen:

- `users`, `addresses`
- `categories`, `products`, `product_variants`, `product_images`, `product_categories`, `inventory`
- `carts`, `cart_items`, `orders`, `order_items`, `payments`, `shipments`
- `connectors`, `connector_jobs`

Hinweis: JSON‑Spalten sinnvoll einsetzen, aber kritische Felder als normale Spalten halten (Indexierbarkeit).

---

## 6) Beispiel‑DDL (MySQL)

Die DDL‑Beispiele sind für MySQL 8 ausgelegt; UUIDs als `BINARY(16)` speichern (mit `UUID_TO_BIN` / `BIN_TO_UUID`).

```sql
CREATE TABLE users (
  id BINARY(16) PRIMARY KEY,
  email VARCHAR(191) NOT NULL UNIQUE,
  password_hash VARCHAR(191) NOT NULL,
  role ENUM('kunde','calisan','admin') NOT NULL DEFAULT 'kunde',
  name VARCHAR(191),
  created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
) ENGINE=InnoDB;

CREATE TABLE categories (
  id BINARY(16) PRIMARY KEY,
  parent_id BINARY(16),
  slug VARCHAR(191) NOT NULL UNIQUE,
  name VARCHAR(191) NOT NULL,
  path TEXT,
  FOREIGN KEY (parent_id) REFERENCES categories(id) ON DELETE SET NULL
) ENGINE=InnoDB;

CREATE TABLE products (
  id BINARY(16) PRIMARY KEY,
  sku VARCHAR(64) NOT NULL UNIQUE,
  name VARCHAR(191) NOT NULL,
  description TEXT,
  is_active BOOLEAN NOT NULL DEFAULT TRUE,
  created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
) ENGINE=InnoDB;

CREATE TABLE product_variants (
  id BINARY(16) PRIMARY KEY,
  product_id BINARY(16) NOT NULL,
  sku VARCHAR(64) NOT NULL UNIQUE,
  price DECIMAL(10,2) NOT NULL,
  currency CHAR(3) NOT NULL DEFAULT 'EUR',
  is_active BOOLEAN NOT NULL DEFAULT TRUE,
  FOREIGN KEY (product_id) REFERENCES products(id) ON DELETE CASCADE
) ENGINE=InnoDB;

CREATE TABLE inventory (
  id BINARY(16) PRIMARY KEY,
  variant_id BINARY(16) NOT NULL,
  qty INT NOT NULL,
  safety_stock INT NOT NULL DEFAULT 0,
  FOREIGN KEY (variant_id) REFERENCES product_variants(id) ON DELETE CASCADE
) ENGINE=InnoDB;

CREATE TABLE product_images (
  id BINARY(16) PRIMARY KEY,
  product_id BINARY(16) NOT NULL,
  url TEXT NOT NULL,
  alt VARCHAR(191),
  FOREIGN KEY (product_id) REFERENCES products(id) ON DELETE CASCADE
) ENGINE=InnoDB;

CREATE TABLE product_categories (
  product_id BINARY(16) NOT NULL,
  category_id BINARY(16) NOT NULL,
  PRIMARY KEY (product_id, category_id),
  FOREIGN KEY (product_id) REFERENCES products(id) ON DELETE CASCADE,
  FOREIGN KEY (category_id) REFERENCES categories(id) ON DELETE CASCADE
) ENGINE=InnoDB;

CREATE TABLE carts (
  id BINARY(16) PRIMARY KEY,
  user_id BINARY(16),
  status ENUM('active','converted','abandoned') NOT NULL DEFAULT 'active',
  created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
  FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE SET NULL
) ENGINE=InnoDB;

CREATE TABLE cart_items (
  id BINARY(16) PRIMARY KEY,
  cart_id BINARY(16) NOT NULL,
  variant_id BINARY(16) NOT NULL,
  qty INT NOT NULL,
  unit_price DECIMAL(10,2) NOT NULL,
  FOREIGN KEY (cart_id) REFERENCES carts(id) ON DELETE CASCADE,
  FOREIGN KEY (variant_id) REFERENCES product_variants(id) ON DELETE RESTRICT
) ENGINE=InnoDB;

CREATE TABLE orders (
  id BINARY(16) PRIMARY KEY,
  user_id BINARY(16) NOT NULL,
  number VARCHAR(32) NOT NULL UNIQUE,
  status ENUM('new','paid','packed','shipped','delivered','cancelled','refunded') NOT NULL DEFAULT 'new',
  totals JSON,
  created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
  FOREIGN KEY (user_id) REFERENCES users(id)
) ENGINE=InnoDB;

CREATE TABLE order_items (
  id BINARY(16) PRIMARY KEY,
  order_id BINARY(16) NOT NULL,
  variant_id BINARY(16) NOT NULL,
  qty INT NOT NULL,
  unit_price DECIMAL(10,2) NOT NULL,
  FOREIGN KEY (order_id) REFERENCES orders(id) ON DELETE CASCADE,
  FOREIGN KEY (variant_id) REFERENCES product_variants(id)
) ENGINE=InnoDB;

CREATE TABLE payments (
  id BINARY(16) PRIMARY KEY,
  order_id BINARY(16) NOT NULL,
  provider VARCHAR(64) NOT NULL,
  amount DECIMAL(10,2) NOT NULL,
  status ENUM('pending','authorized','paid','failed','refunded') NOT NULL,
  payload JSON,
  FOREIGN KEY (order_id) REFERENCES orders(id) ON DELETE CASCADE
) ENGINE=InnoDB;

CREATE TABLE shipments (
  id BINARY(16) PRIMARY KEY,
  order_id BINARY(16) NOT NULL,
  carrier VARCHAR(64) NOT NULL,
  tracking_no VARCHAR(64),
  status ENUM('pending','shipped','delivered') NOT NULL,
  payload JSON,
  FOREIGN KEY (order_id) REFERENCES orders(id) ON DELETE CASCADE
) ENGINE=InnoDB;

CREATE TABLE connectors (
  id BINARY(16) PRIMARY KEY,
  name VARCHAR(64) NOT NULL,
  type ENUM('feed','api') NOT NULL,
  credentials JSON,
  is_active BOOLEAN NOT NULL DEFAULT TRUE
) ENGINE=InnoDB;

CREATE TABLE connector_jobs (
  id BINARY(16) PRIMARY KEY,
  connector_id BINARY(16) NOT NULL,
  kind ENUM('import','export') NOT NULL,
  status ENUM('pending','running','done','failed') NOT NULL DEFAULT 'pending',
  started_at TIMESTAMP,
  finished_at TIMESTAMP,
  log TEXT,
  FOREIGN KEY (connector_id) REFERENCES connectors(id) ON DELETE CASCADE
) ENGINE=InnoDB;
```

---

## 7) API‑Skizzen (REST)

Auth:

- `POST /api/auth/register` {email, password, name}
- `POST /api/auth/login` -> {access_token, refresh_token}
- `POST /api/auth/refresh`
- `POST /api/auth/logout`

Catalog:

- `GET /api/categories` (Baum)
- `GET /api/products` (Paging, Filter, q=suche)
- `GET /api/products/:id`
- `GET /api/variants/:id`

Cart & Checkout (kunde):

- `GET /api/cart`
- `POST /api/cart/items` {variant_id, qty}
- `PATCH /api/cart/items/:id` {qty}
- `DELETE /api/cart/items/:id`
- `POST /api/checkout` -> erzeugt Order, liefert Payment‑Intent/Link (Mock)

Admin/Operator (RBAC):

- `POST /api/admin/products` (CRUD)
- `POST /api/admin/variants`
- `PATCH /api/admin/stock` {variant_id, delta}
- `GET /api/admin/orders` (filter status)
- `PATCH /api/admin/orders/:id/status` {status}
- `POST /api/admin/connectors` (Anlegen/konfigurieren)
- `POST /api/admin/connectors/:id/run` (Job auslösen)

---

## 8) Backend‑Skelette (Kurz, Rust + Axum)

Das Projekt enthält Beispiel‑Module für Router, DB‑Init, RBAC‑Middleware und einfache Handler. Eine minimal funktionierende `main.rs` bindet die Router und das DB‑Pool.

RBAC‑Guard (vereinfachtes Beispiel):

```rust
use axum::extract::FromRequestParts;
use jsonwebtoken::{DecodingKey, Validation};
use uuid::Uuid;

#[derive(serde::Deserialize)]
struct Claims { sub: Uuid, role: String, exp: usize }

#[derive(Clone)]
pub struct Auth { pub user_id: Uuid, pub role: String }

// Implementierung von FromRequestParts für Auth: Token aus Header prüfen, Claims decodieren
```

Handler‑Beispiel (Admin Orders):

```rust
async fn admin_list_orders(auth: Auth, State(pool): State<MySqlPool>) -> impl IntoResponse {
  require_role(&auth, &["admin", "calisan"]).map_err(|e| e)?;
  // Orders laden und returnen
}
```

---

## 9) Frontend‑Skizze (Next.js, App Router)

Wichtige Pfade:

- `apps/web/src/app/catalog/page.tsx` — Katalogseite
- `apps/web/src/app/product/[id]/page.tsx` — Produktdetail
- `apps/web/src/app/cart/page.tsx` — Warenkorb
- `apps/web/src/app/admin/*` — Admin UI

API‑Client: `lib/api.ts` als zentraler Fetcher; TanStack Query für Server‑State.

Lokale Entwicklung: Frontend auf `3000`, Backend auf `3001`. Proxy in Next.js konfigurierbar, damit `fetch('/api/...')` zu `http://localhost:3001/api/...` geleitet wird.

---

## 10) Lokale Umgebung (Docker Compose)

Beispiel `infra/docker-compose.yml` startet `db`, `api`, `web`. DB: MySQL 8.

Kurzbefehle (bash):

```
docker compose -f infra/docker-compose.yml up -d --build
docker compose -f infra/docker-compose.yml logs -f
docker compose -f infra/docker-compose.yml down -v
```

Migration: `sqlx migrate run` in der API‑Umgebung ausführen.

---

## 11) Wichtige Workflows

Order‑Erstellung (Kurz):

1. Artikel in den Warenkorb legen → Backend validiert Preis & Verfügbarkeit
2. Checkout: Adresse + Summary → `orders` erstellen, `order_items` persistieren
3. Payment (Mock) → `payments` anlegen, bei Erfolg `orders.status = paid`
4. Fulfillment: Packing → Shipment → Delivered

Marktplatz‑Sync: periodische Import/Export‑Jobs verarbeiten Feeds (CSV/XML) und mappen SKUs/Barcodes.

---

## 12) Sicherheit & Qualität

- Passwörter: `argon2id`
- Input‑Validation: `zod`/`validator`
- Rate‑Limiting, CORS, Security Headers
- Strukturierte Logs: `tracing`
- Tests: `#[tokio::test]` + Reqwest für Backend; Playwright/Cypress für Frontend

---

## 13) CI/CD

- GitHub Actions: Rust fmt/clippy/test, Node lint/test
- Multi‑stage Docker builds (cargo‑chef optional)
- Deploy‑Targets: VPS / Kubernetes / Fly.io

---

## 14) Roadmap (Kurz)

1. Repo‑Struktur anlegen (`apps/api`, `apps/web`, `infra`)
2. DDL → Migrations erzeugen und laufen lassen
3. Backend: Health, Auth, Catalog‑GET, DB‑Pool, RBAC
4. Frontend: Katalogansicht, Produktdetail, Warenkorb
5. Checkout & Orders
6. Admin: Produkt CRUD, Lagerverwaltung
7. Connector‑Jobs

---

## 15) Beispiele (Kurz)

Rust: vereinfachter Register‑Handler (siehe `apps/api/src/routes/auth.rs` im Repo)

Next.js: SSR/Server Components für die Katalogseite (`apps/web/src/app/catalog/page.tsx`) mit `fetch(process.env.NEXT_PUBLIC_API + '/api/products')`.

---

## 16) Nächste Schritte (Empfehlung)

- `.env` in `apps/api` anlegen und `DATABASE_URL` setzen
- DB starten (`docker compose up -d`) und `sqlx migrate run` ausführen
- API starten (`cargo run`) und `GET /api/health` prüfen
- Web starten (`pnpm dev` / `npm run dev`) und Katalogseite prüfen

Wenn du möchtest, implementiere ich als nächsten Schritt `auth/login` + JWT sowie die `cart`‑Endpoints.

---

Wenn du Anpassungen am Stil oder an der Tiefe möchtest, sag kurz Bescheid — ich passe die `README.md` an.
