# Librerías locales

- `supabase-js.js` — `@supabase/supabase-js` **2.121.0**, bundle UMD (`dist/umd/supabase.js`).
  Se sirve desde `/vendor/supabase-js.js` para no depender de `cdn.jsdelivr.net`.
- `LICENSE-supabase-js.txt` — licencia MIT del paquete.

## Actualizar

```bash
npm install @supabase/supabase-js@2
cp node_modules/@supabase/supabase-js/dist/umd/supabase.js vendor/supabase-js.js
```

La versión instalada está fijada en `package-lock.json`.
