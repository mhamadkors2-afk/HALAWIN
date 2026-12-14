-- HALAWIN migration 0026: global radio availability switch.
-- Radio remains enabled by default to preserve the current user experience.
INSERT INTO public.feature_flags(key, enabled, rollout_percent, description)
VALUES ('radio.enabled', true, 100, 'Global radio availability for HALAWIN users')
ON CONFLICT (key) DO NOTHING;
