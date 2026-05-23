-- Unify in-app notifications for all users (admin, finance, registrar, students).
-- Safe to run multiple times.

BEGIN;

CREATE TABLE IF NOT EXISTS public.app_notifications (
  notification_id BIGSERIAL PRIMARY KEY,
  firebase_uid VARCHAR(255),
  user_id INTEGER,
  title TEXT NOT NULL,
  body TEXT NOT NULL,
  data JSONB NOT NULL DEFAULT '{}'::jsonb,
  is_read BOOLEAN NOT NULL DEFAULT FALSE,
  created_at TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT NOW()
);

ALTER TABLE public.app_notifications ADD COLUMN IF NOT EXISTS user_id INTEGER;
ALTER TABLE public.app_notifications ALTER COLUMN firebase_uid DROP NOT NULL;

CREATE INDEX IF NOT EXISTS idx_app_notifications_firebase_uid
  ON public.app_notifications (firebase_uid, is_read, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_app_notifications_user_id
  ON public.app_notifications (user_id, is_read, created_at DESC);

COMMIT;
