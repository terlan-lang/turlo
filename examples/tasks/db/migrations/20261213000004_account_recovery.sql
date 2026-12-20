-- +terlan Up
CREATE TABLE task_accounts (
    email text PRIMARY KEY,
    verified boolean NOT NULL DEFAULT false,
    password_hash text NOT NULL,
    session_epoch bigint NOT NULL DEFAULT 0,
    verify_digest text,
    verify_until timestamptz,
    reset_digest text,
    reset_until timestamptz
);

CREATE FUNCTION invalidate_address() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    NEW.verified := false;
    NEW.verify_digest := NULL;
    NEW.verify_until := NULL;
    NEW.reset_digest := NULL;
    NEW.reset_until := NULL;
    NEW.session_epoch := OLD.session_epoch + 1;
    RETURN NEW;
END $$;

CREATE TRIGGER address_changed BEFORE UPDATE OF email ON task_accounts
    FOR EACH ROW WHEN (OLD.email IS DISTINCT FROM NEW.email)
    EXECUTE FUNCTION invalidate_address();
