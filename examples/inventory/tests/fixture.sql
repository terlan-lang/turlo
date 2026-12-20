INSERT INTO warehouses (project, code, display_name)
VALUES ('alpha', 'main', 'North'), ('beta', 'main', 'South');
INSERT INTO products (project, code, warehouse, product_description)
VALUES ('alpha', 'Sam''s bolt', 'main', NULL);
INSERT INTO products (project, code, warehouse, product_description, quantity)
VALUES ('beta', 'Sam''s bolt', 'main', '', 9);

CREATE EXTENSION pg_stat_statements;
INSERT INTO warehouses (project, code, display_name)
VALUES ('gamma', 'main', 'Central'), ('gamma', 'west', 'Annex');
INSERT INTO products (project, code, warehouse, product_description, quantity)
VALUES ('gamma', 'c', 'main', NULL, 5), ('gamma', 'a', 'west', '', 5),
       ('gamma', 'b', 'main', NULL, 5), ('gamma', 'd', 'west', NULL, 6);

UPDATE products SET backup = 'west' WHERE project = 'gamma' AND code IN ('b', 'c');
UPDATE products SET backup = 'main' WHERE project = 'alpha';

INSERT INTO warehouses (project, code, display_name)
VALUES ('path-a', 'main', 'North'), ('path-a', 'west', 'Annex'), ('path-b', 'main', 'South');
INSERT INTO products (project, code, warehouse, backup, quantity)
VALUES ('path-a', 'one', 'main', 'west', 4), ('path-a', 'two', 'west', NULL, 2),
       ('path-b', 'one', 'main', NULL, 4);
INSERT INTO reservations (project, code, product)
VALUES ('path-a', 'a', 'one'), ('path-a', 'b', NULL), ('path-a', 'c', 'two'),
       ('path-a', 'd', 'one'), ('path-b', 'a', 'one');

-- Both target types and both projects deliberately reuse the same code.
INSERT INTO warehouses (project, code, display_name)
VALUES ('notes-a', 'same', 'North'), ('notes-b', 'same', 'South');
INSERT INTO products (project, code, warehouse, quantity)
VALUES ('notes-a', 'same', 'same', 7), ('notes-b', 'same', 'same', 9);

-- Both intermediate products must compete in the same warehouse window.
INSERT INTO warehouses (project, code, display_name)
VALUES ('through', 'main', 'North'), ('through', 'west', 'Annex');
INSERT INTO products (project, code, warehouse, backup, quantity)
VALUES ('through', 'one', 'main', 'west', 5), ('through', 'two', 'main', NULL, 5),
       ('through', 'three', 'west', NULL, 0);
INSERT INTO reservations (project, code, product)
VALUES ('through', 'b', 'one'), ('through', 'd', 'one'), ('through', 'a', 'two'),
       ('through', 'c', 'three'), ('through', 'e', NULL);

-- Numeric ordering must survive conversion to text for exact report totals.
INSERT INTO warehouses (project, code, display_name)
VALUES ('report-order', 'small', 'Shelf'), ('report-order', 'bulk', 'Depot');
INSERT INTO products (project, code, warehouse, quantity)
VALUES ('report-order', 'one', 'bulk', 5000000000000000000),
       ('report-order', 'two', 'bulk', 5000000000000000000),
       ('report-order', 'three', 'small', 9);

-- Match one revision, leave one stale and include a catalog-only code.
INSERT INTO catalog_aliases (project, code, external_code, label, revision)
VALUES ('gamma', 'a', 'external-a', 'Current', 1),
       ('gamma', 'b', 'external-b', 'Stale', 2),
       ('gamma', 'e', 'external-e', 'Incoming', 1),
       ('other-catalog', 'a', 'external-a', 'Other project', 1);

-- Three connected warehouses form a cycle. The fourth has no backup route.
INSERT INTO warehouses (project, code, display_name)
VALUES ('network', 'main', 'Central'), ('network', 'west', 'Annex'),
       ('network', 'east', 'Stores'), ('network', 'south', 'Isolated');
INSERT INTO products (project, code, warehouse, backup)
VALUES ('network', 'one', 'main', 'west'), ('network', 'two', 'west', 'east'),
       ('network', 'three', 'east', 'main');

INSERT INTO profiles (project, code, settings, notes) VALUES
    ('documents', 'a', '{"items":[{"label":"Mug"},{"label":"Cup"},null]}', '{"title":"Shelf"}'),
    ('documents', 'b', '{"items":[]}', NULL),
    ('documents', 'c', '{}', 'null'),
    ('other-documents', 'a', '{"items":[{"label":"Private"}]}', NULL);
