/* ============================
   BestPrice: DB + Schema (MSSQL)
   ============================ */
IF DB_ID(N'BestPrice') IS NULL
BEGIN
  CREATE DATABASE BestPrice;
END
GO
USE BestPrice;
GO

-- Рекомендуемые опции
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

/* ============================
   1) Справочники / Статусы
   ============================ */
IF OBJECT_ID('dbo.region','U') IS NOT NULL DROP TABLE dbo.region;
IF OBJECT_ID('dbo.currency','U') IS NOT NULL DROP TABLE dbo.currency;
IF OBJECT_ID('dbo.order_status','U') IS NOT NULL DROP TABLE dbo.order_status;
IF OBJECT_ID('dbo.payment_status','U') IS NOT NULL DROP TABLE dbo.payment_status;
IF OBJECT_ID('dbo.payment_provider','U') IS NOT NULL DROP TABLE dbo.payment_provider;
GO

CREATE TABLE dbo.region (
  region_id     INT IDENTITY(1,1) PRIMARY KEY,
  code          NVARCHAR(16) NOT NULL UNIQUE,   -- 'EU','US','RU' и т.п.
  name          NVARCHAR(100) NOT NULL
);

CREATE TABLE dbo.currency (
  currency_code CHAR(3)      NOT NULL PRIMARY KEY,  -- ISO 4217
  name          NVARCHAR(50) NOT NULL
);

CREATE TABLE dbo.order_status (
  code         NVARCHAR(32)  NOT NULL PRIMARY KEY,  -- 'pending','paid',...
  description  NVARCHAR(200) NOT NULL
);

CREATE TABLE dbo.payment_status (
  code         NVARCHAR(32)  NOT NULL PRIMARY KEY,  -- 'initiated','authorized',...
  description  NVARCHAR(200) NOT NULL
);

CREATE TABLE dbo.payment_provider (
  code NVARCHAR(32) NOT NULL PRIMARY KEY,           -- 'stripe','paypal',...
  name NVARCHAR(100) NOT NULL
);
GO

/* ============================
   2) Пользователи / Издатели
   ============================ */
IF OBJECT_ID('dbo.app_user','U') IS NOT NULL DROP TABLE dbo.app_user;
IF OBJECT_ID('dbo.publisher','U') IS NOT NULL DROP TABLE dbo.publisher;
GO

CREATE TABLE dbo.app_user (
  user_id       BIGINT IDENTITY(1,1) PRIMARY KEY,
  email         NVARCHAR(320) NOT NULL UNIQUE,       -- уникальный email
  password_hash NVARCHAR(400) NOT NULL,
  created_at    DATETIME2(3)  NOT NULL CONSTRAINT DF_app_user_created_at DEFAULT SYSUTCDATETIME()
);

CREATE TABLE dbo.publisher (
  publisher_id BIGINT IDENTITY(1,1) PRIMARY KEY,
  name         NVARCHAR(200) NOT NULL,
  contact_email NVARCHAR(320) NULL
);
GO

/* ============================
   3) Каталог / Теги / SKU
   ============================ */
IF OBJECT_ID('dbo.product_tag','U') IS NOT NULL DROP TABLE dbo.product_tag;
IF OBJECT_ID('dbo.tag','U') IS NOT NULL DROP TABLE dbo.tag;
IF OBJECT_ID('dbo.product_edition','U') IS NOT NULL DROP TABLE dbo.product_edition;
IF OBJECT_ID('dbo.product','U') IS NOT NULL DROP TABLE dbo.product;
GO

CREATE TABLE dbo.product (
  product_id   BIGINT IDENTITY(1,1) PRIMARY KEY,
  publisher_id BIGINT     NOT NULL,
  title        NVARCHAR(300) NOT NULL,
  slug         NVARCHAR(300) NOT NULL UNIQUE,
  description  NVARCHAR(MAX) NULL,
  released_at  DATE NULL,
  created_at   DATETIME2(3) NOT NULL CONSTRAINT DF_product_created_at DEFAULT SYSUTCDATETIME(),
  CONSTRAINT FK_product_publisher
    FOREIGN KEY (publisher_id) REFERENCES dbo.publisher(publisher_id)
      ON UPDATE NO ACTION ON DELETE NO ACTION
);

CREATE TABLE dbo.product_edition (
  edition_id BIGINT IDENTITY(1,1) PRIMARY KEY,
  product_id BIGINT NOT NULL,
  name       NVARCHAR(120) NOT NULL,           -- "Standard","Deluxe"
  sku        NVARCHAR(120) NOT NULL UNIQUE,
  CONSTRAINT FK_edition_product
    FOREIGN KEY (product_id) REFERENCES dbo.product(product_id)
      ON UPDATE NO ACTION ON DELETE CASCADE
);

CREATE TABLE dbo.tag (
  tag_id INT IDENTITY(1,1) PRIMARY KEY,
  name   NVARCHAR(100) NOT NULL UNIQUE
);

CREATE TABLE dbo.product_tag (
  product_id BIGINT NOT NULL,
  tag_id     INT    NOT NULL,
  CONSTRAINT PK_product_tag PRIMARY KEY (product_id, tag_id),
  CONSTRAINT FK_product_tag_product FOREIGN KEY (product_id)
    REFERENCES dbo.product(product_id) ON DELETE CASCADE,
  CONSTRAINT FK_product_tag_tag FOREIGN KEY (tag_id)
    REFERENCES dbo.tag(tag_id) ON DELETE CASCADE
);
GO

/* ============================
   4) Цены по региону/валюте/периоду
   ============================ */
IF OBJECT_ID('dbo.product_price','U') IS NOT NULL DROP TABLE dbo.product_price;
GO

CREATE TABLE dbo.product_price (
  edition_id     BIGINT     NOT NULL,
  region_id      INT        NOT NULL,
  currency_code  CHAR(3)    NOT NULL,
  valid_from     DATETIME2(3) NOT NULL,
  valid_to       DATETIME2(3) NULL,              -- NULL = по сейчас
  base_price_cents INT      NOT NULL CHECK (base_price_cents >= 0),
  promo_price_cents INT     NULL CHECK (promo_price_cents IS NULL OR promo_price_cents >= 0),
  CONSTRAINT PK_product_price PRIMARY KEY (edition_id, region_id, currency_code, valid_from),
  CONSTRAINT FK_pp_edition   FOREIGN KEY (edition_id)    REFERENCES dbo.product_edition(edition_id) ON DELETE CASCADE,
  CONSTRAINT FK_pp_region    FOREIGN KEY (region_id)     REFERENCES dbo.region(region_id),
  CONSTRAINT FK_pp_currency  FOREIGN KEY (currency_code) REFERENCES dbo.currency(currency_code)
);
-- Индекс для быстрого выбора последней записи по периоду
CREATE INDEX IX_product_price_lookup
  ON dbo.product_price (edition_id, region_id, currency_code, valid_from DESC);
GO

/* ============================
   5) Акции и купоны
   ============================ */
IF OBJECT_ID('dbo.promotion_product','U') IS NOT NULL DROP TABLE dbo.promotion_product;
IF OBJECT_ID('dbo.promotion','U') IS NOT NULL DROP TABLE dbo.promotion;
IF OBJECT_ID('dbo.coupon_redemption','U') IS NOT NULL DROP TABLE dbo.coupon_redemption;
IF OBJECT_ID('dbo.coupon','U') IS NOT NULL DROP TABLE dbo.coupon;
GO

CREATE TABLE dbo.promotion (
  promotion_id BIGINT IDENTITY(1,1) PRIMARY KEY,
  name         NVARCHAR(200) NOT NULL,
  starts_at    DATETIME2(3)  NOT NULL,
  ends_at      DATETIME2(3)  NOT NULL,
  discount_percent DECIMAL(5,2) NULL CHECK (discount_percent BETWEEN 0 AND 100),
  active       BIT NOT NULL CONSTRAINT DF_promotion_active DEFAULT (1)
);

CREATE TABLE dbo.promotion_product (
  promotion_id BIGINT NOT NULL,
  edition_id   BIGINT NOT NULL,
  CONSTRAINT PK_promotion_product PRIMARY KEY (promotion_id, edition_id),
  CONSTRAINT FK_pp_promotion FOREIGN KEY (promotion_id) REFERENCES dbo.promotion(promotion_id) ON DELETE CASCADE,
  CONSTRAINT FK_pp_edition2  FOREIGN KEY (edition_id)   REFERENCES dbo.product_edition(edition_id) ON DELETE CASCADE
);

CREATE TABLE dbo.coupon (
  coupon_id        BIGINT IDENTITY(1,1) PRIMARY KEY,
  code             NVARCHAR(64) NOT NULL UNIQUE,
  starts_at        DATETIME2(3) NOT NULL,
  ends_at          DATETIME2(3) NOT NULL,
  discount_percent DECIMAL(5,2) NULL CHECK (discount_percent BETWEEN 0 AND 100),
  max_redemptions  INT NULL CHECK (max_redemptions IS NULL OR max_redemptions > 0)
);

CREATE TABLE dbo.coupon_redemption (
  coupon_id   BIGINT NOT NULL,
  order_id    BIGINT NOT NULL,
  user_id     BIGINT NOT NULL,
  redeemed_at DATETIME2(3) NOT NULL CONSTRAINT DF_coupon_redemption_redeemed_at DEFAULT SYSUTCDATETIME(),
  CONSTRAINT PK_coupon_redemption PRIMARY KEY (coupon_id, order_id),
  CONSTRAINT UQ_coupon_user UNIQUE (coupon_id, user_id),
  CONSTRAINT FK_cr_coupon  FOREIGN KEY (coupon_id) REFERENCES dbo.coupon(coupon_id) ON DELETE CASCADE,
  CONSTRAINT FK_cr_user    FOREIGN KEY (user_id)   REFERENCES dbo.app_user(user_id),
  -- FK на order создадим после определения dbo.[order]
  -- (добавим ниже ALTER TABLE ... ADD CONSTRAINT ...)
  CONSTRAINT CK_cr_dates CHECK (redeemed_at IS NOT NULL)
);
GO

/* ============================
   6) Заказы / Платежи
   ============================ */
IF OBJECT_ID('dbo.payment','U') IS NOT NULL DROP TABLE dbo.payment;
IF OBJECT_ID('dbo.order_item','U') IS NOT NULL DROP TABLE dbo.order_item;
IF OBJECT_ID('dbo.[order]','U') IS NOT NULL DROP TABLE dbo.[order];
GO

CREATE TABLE dbo.[order] (
  order_id      BIGINT IDENTITY(1,1) PRIMARY KEY,
  user_id       BIGINT NOT NULL,
  status        NVARCHAR(32) NOT NULL,
  currency_code CHAR(3) NOT NULL,
  total_cents   INT NOT NULL CHECK (total_cents >= 0),
  created_at    DATETIME2(3) NOT NULL CONSTRAINT DF_order_created_at DEFAULT SYSUTCDATETIME(),
  CONSTRAINT FK_order_user     FOREIGN KEY (user_id)       REFERENCES dbo.app_user(user_id),
  CONSTRAINT FK_order_status   FOREIGN KEY (status)        REFERENCES dbo.order_status(code),
  CONSTRAINT FK_order_currency FOREIGN KEY (currency_code) REFERENCES dbo.currency(currency_code)
);
CREATE INDEX IX_order_user_created ON dbo.[order](user_id, created_at DESC);

CREATE TABLE dbo.order_item (
  order_id    BIGINT NOT NULL,
  edition_id  BIGINT NOT NULL,
  qty         INT    NOT NULL CHECK (qty > 0),
  price_cents INT    NOT NULL CHECK (price_cents >= 0), -- зафиксированная цена позиции
  CONSTRAINT PK_order_item PRIMARY KEY (order_id, edition_id),
  CONSTRAINT FK_oi_order   FOREIGN KEY (order_id)   REFERENCES dbo.[order](order_id) ON DELETE CASCADE,
  CONSTRAINT FK_oi_edition FOREIGN KEY (edition_id) REFERENCES dbo.product_edition(edition_id)
);

CREATE TABLE dbo.payment (
  payment_id     BIGINT IDENTITY(1,1) PRIMARY KEY,
  order_id       BIGINT NOT NULL UNIQUE,
  provider       NVARCHAR(32) NOT NULL,
  provider_tx_id NVARCHAR(128) NULL UNIQUE, -- идемпотентность
  status         NVARCHAR(32) NOT NULL,
  amount_cents   INT NOT NULL CHECK (amount_cents >= 0),
  created_at     DATETIME2(3) NOT NULL CONSTRAINT DF_payment_created_at DEFAULT SYSUTCDATETIME(),
  CONSTRAINT FK_payment_order    FOREIGN KEY (order_id) REFERENCES dbo.[order](order_id) ON DELETE CASCADE,
  CONSTRAINT FK_payment_provider FOREIGN KEY (provider) REFERENCES dbo.payment_provider(code),
  CONSTRAINT FK_payment_status   FOREIGN KEY (status)   REFERENCES dbo.payment_status(code)
);

-- Дозавязываем coupon_redemption → order теперь, когда order создан
ALTER TABLE dbo.coupon_redemption
  ADD CONSTRAINT FK_cr_order FOREIGN KEY (order_id) REFERENCES dbo.[order](order_id) ON DELETE CASCADE;
GO

/* ============================
   7) Выдача лицензий/файлов
   ============================ */
IF OBJECT_ID('dbo.license','U') IS NOT NULL DROP TABLE dbo.license;
IF OBJECT_ID('dbo.license_stock','U') IS NOT NULL DROP TABLE dbo.license_stock;
GO

CREATE TABLE dbo.license_stock (
  stock_id    BIGINT IDENTITY(1,1) PRIMARY KEY,
  edition_id  BIGINT NOT NULL,
  key_text    NVARCHAR(400) NULL UNIQUE, -- может быть NULL для файловой выдачи
  is_assigned BIT NOT NULL CONSTRAINT DF_license_stock_is_assigned DEFAULT (0),
  created_at  DATETIME2(3) NOT NULL CONSTRAINT DF_license_stock_created_at DEFAULT SYSUTCDATETIME(),
  CONSTRAINT FK_ls_edition FOREIGN KEY (edition_id) REFERENCES dbo.product_edition(edition_id) ON DELETE CASCADE
);

CREATE TABLE dbo.license (
  license_id     BIGINT IDENTITY(1,1) PRIMARY KEY,
  order_id       BIGINT  NOT NULL,
  edition_id     BIGINT  NOT NULL,
  stock_id       BIGINT  NULL,
  download_url   NVARCHAR(1000) NULL,
  max_activations INT     NULL CONSTRAINT DF_license_max_activations DEFAULT (1),
  issued_at      DATETIME2(3) NOT NULL CONSTRAINT DF_license_issued_at DEFAULT SYSUTCDATETIME(),
  CONSTRAINT UQ_license_order_edition UNIQUE (order_id, edition_id),
  CONSTRAINT FK_license_order   FOREIGN KEY (order_id)   REFERENCES dbo.[order](order_id) ON DELETE CASCADE,
  CONSTRAINT FK_license_edition FOREIGN KEY (edition_id) REFERENCES dbo.product_edition(edition_id),
  CONSTRAINT FK_license_stock   FOREIGN KEY (stock_id)   REFERENCES dbo.license_stock(stock_id)
);
GO

/* ============================
   8) Отзывы и аудит
   ============================ */
IF OBJECT_ID('dbo.review','U') IS NOT NULL DROP TABLE dbo.review;
IF OBJECT_ID('dbo.audit_log','U') IS NOT NULL DROP TABLE dbo.audit_log;
GO

CREATE TABLE dbo.review (
  review_id  BIGINT IDENTITY(1,1) PRIMARY KEY,
  user_id    BIGINT NOT NULL,
  product_id BIGINT NOT NULL,
  rating     INT    NOT NULL CHECK (rating BETWEEN 1 AND 5),
  body       NVARCHAR(MAX) NULL,
  created_at DATETIME2(3) NOT NULL CONSTRAINT DF_review_created_at DEFAULT SYSUTCDATETIME(),
  CONSTRAINT UQ_review_user_product UNIQUE (user_id, product_id),
  CONSTRAINT FK_review_user    FOREIGN KEY (user_id)    REFERENCES dbo.app_user(user_id)    ON DELETE CASCADE,
  CONSTRAINT FK_review_product FOREIGN KEY (product_id) REFERENCES dbo.product(product_id) ON DELETE CASCADE
);

CREATE TABLE dbo.audit_log (
  audit_id    BIGINT IDENTITY(1,1) PRIMARY KEY,
  user_id     BIGINT NULL,
  action      NVARCHAR(64) NOT NULL,          -- 'ORDER_PAID','LICENSE_ISSUED',...
  entity_type NVARCHAR(64) NOT NULL,          -- 'order','license',...
  entity_id   BIGINT NOT NULL,
  created_at  DATETIME2(3) NOT NULL CONSTRAINT DF_audit_created_at DEFAULT SYSUTCDATETIME(),
  details     NVARCHAR(MAX) NULL              -- можно хранить JSON; опционально:
  -- ,CONSTRAINT CK_audit_details_json CHECK (details IS NULL OR ISJSON(details) = 1)
);
ALTER TABLE dbo.audit_log
  ADD CONSTRAINT FK_audit_user FOREIGN KEY (user_id) REFERENCES dbo.app_user(user_id);
GO

/* ============================
   9) Индексы производительности
   ============================ */
-- Каталог/поиск
CREATE INDEX IX_product_slug ON dbo.product(slug);
-- Быстрый фильтр по SKU
CREATE INDEX IX_edition_sku  ON dbo.product_edition(sku);
-- История заказов пользователя
CREATE INDEX IX_order_user_created2 ON dbo.[order](user_id, created_at DESC);
-- Связи для отзывов
CREATE INDEX IX_review_product ON dbo.review(product_id);
-- Лицензии по заказу
CREATE INDEX IX_license_order ON dbo.license(order_id);
GO

/* ============================
   10) Инициализация справочников (пример)
   ============================ */
IF NOT EXISTS (SELECT 1 FROM dbo.order_status)
BEGIN
  INSERT INTO dbo.order_status(code, description)
  VALUES (N'pending',N'Создан, ожидает оплаты'),
         (N'paid',N'Оплачен'),
         (N'failed',N'Оплата не удалась'),
         (N'fulfilled',N'Выдано'),
         (N'refunded',N'Возврат'),
         (N'cancelled',N'Отменён');
END

IF NOT EXISTS (SELECT 1 FROM dbo.payment_status)
BEGIN
  INSERT INTO dbo.payment_status(code, description)
  VALUES (N'initiated',N'Инициализировано'),
         (N'authorized',N'Сумма авторизована'),
         (N'captured',N'Списано'),
         (N'failed',N'Ошибка'),
         (N'refunded',N'Возврат');
END

IF NOT EXISTS (SELECT 1 FROM dbo.payment_provider)
BEGIN
  INSERT INTO dbo.payment_provider(code,name)
  VALUES (N'stripe',N'Stripe'),
         (N'paypal',N'PayPal');
END
GO
