/*
# Deduplicate admin_update_entry RPC

1. Purpose
- The admin panel failed with PGRST203 "Could not choose the best candidate function"
  because two overloads of `admin_update_entry` existed (a 6-arg and a 7-arg version).
  Postgres could not resolve which to call, so every admin update request failed.

2. Changes
- DROPS the old 6-argument overload: `admin_update_entry(text, uuid, int, int, text, text)`.
- DROPS the old 7-argument overload: `admin_update_entry(text, uuid, int, int, text, text, text)`.
- Creates a single unified `admin_update_entry(text, uuid, int, int, text, text DEFAULT NULL, text DEFAULT NULL)`
  that:
  - validates the admin pass phrase;
  - updates constellation, refinement, icon, message and avatar_url of the entry;
  - sets `icon` to 'custom' when a non-empty `new_avatar_url` is provided;
  - clears `avatar_url` when an empty string is passed, keeps it when NULL.
- Function is SECURITY DEFINER with a pinned `search_path = public`.

3. Security
- EXECUTE granted to `anon` and `authenticated` (the admin panel calls it without a signed-in session).
- No changes to table-level RLS or policies.

4. Notes
- Drops use `IF EXISTS` so the migration is safe to re-run.
*/

DROP FUNCTION IF EXISTS public.admin_update_entry(text, uuid, int, int, text, text);
DROP FUNCTION IF EXISTS public.admin_update_entry(text, uuid, integer, integer, text, text, text);

CREATE OR REPLACE FUNCTION public.admin_update_entry(
  pass text,
  entry_id uuid,
  new_constellation integer,
  new_refinement integer,
  new_icon text,
  new_message text DEFAULT NULL,
  new_avatar_url text DEFAULT NULL
)
RETURNS public.altar_entries
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  updated public.altar_entries;
BEGIN
  IF pass IS NULL OR pass <> '085611882398' THEN
    RAISE EXCEPTION 'Доступ запрещён';
  END IF;
  UPDATE public.altar_entries
  SET constellation = new_constellation,
      refinement = new_refinement,
      icon = CASE
        WHEN new_avatar_url IS NOT NULL AND new_avatar_url <> '' THEN 'custom'
        ELSE new_icon
      END,
      message = new_message,
      avatar_url = CASE
        WHEN new_avatar_url IS NULL THEN avatar_url
        WHEN new_avatar_url = '' THEN NULL
        ELSE new_avatar_url
      END
  WHERE id = entry_id
  RETURNING * INTO updated;
  RETURN updated;
END;
$$;

GRANT EXECUTE ON FUNCTION public.admin_update_entry(text, uuid, integer, integer, text, text, text) TO anon, authenticated;
