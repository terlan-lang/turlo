-- +terlan Up
CREATE TYPE profile_visibility AS ENUM ('private', 'team', 'public');
ALTER TABLE profiles ADD COLUMN visibility profile_visibility NOT NULL DEFAULT 'private';
