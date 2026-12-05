# Lessons from Lotte Speelt (Bolt 4.2.6, 2026)

The first migration with this module: lottespeelt.nl, board game reviews in
Dutch and English. 242 reviews, 6 lists, 3 experiences, 8 quotes, a few
pages; 435 media. Done in 17 iterations over about a week. The site's full
plan is in `apps_user/lottespeelt/doc/plan.md`.

## What worked

- **A living plan** (`doc/plan.md`): decisions, open questions and the
  results of each iteration, updated in the same commit as the code.
- **Small iterations with a review**, and separate `Iteration N review: …`
  commits for the changes from the review. Easy to see what changed why.
- **Visual parity first:** keep the old theme's markup and BEM class names,
  so its SCSS works unchanged. Change the design afterwards.
- **Property names that Zotonic sanitizes correctly** (`body*` as HTML,
  `summary` as text, `*_url` as URL). No sanitizing code of our own.
- **Checks with numbers**, not impressions: every URL of the live sitemap in
  every language form, every page view, a second import that must change
  nothing (resource versions before and after), media without depiction,
  photos with GPS. They found real bugs every time.
- **A browser check side by side** with the live site per page type.
- **Fresh reinstall** (`z_install_reinstall:reinstall(site)`) as the final
  test that everything comes back without manual steps.

## What cost time, and what to do instead

1. **Fixtures before the import.** Phase 1 built the front end on hand-made
   fixtures, generated from the dump with Python scripts. Phase 2 then
   imported everything again, and the fixtures had to share names with the
   import (`bolt_refs`, `media_name`, `video_names`) to avoid duplicates.
   *Instead:* run the generic import into the development site in the first
   iterations, and build the templates on real content. Only the site's own
   named pages (home, about, …) are fixtures.
2. **Redirects researched three times** (`rsc_page_path_log`, `page_path`,
   a controller like nom's, then `mod_alternative_uris`). *Instead:* the
   decision is made: old paths in `alternative_uris`, and a `page` dispatch
   rule that only accepts numeric ids. Download the live sitemap at the
   start; it is both the list of URLs to keep and the test.
3. **Saving through `z_datamodel`** looked natural, but it stores its record
   of installed values escaped once more than the database. Every text with
   `&` or `'` then counts as edited and is never updated again. The module
   now saves with hash tracking; never go back to `z_datamodel` for imports.
4. **A bug in a module we depended on** (`mod_alternative_uris` removed all
   redirects of a resource on any save) was only found when testing the
   redirects at the end. *Instead:* test a dependency's behaviour on an
   edit early, not only on the first save.

## Bolt data pitfalls

- The local `var/data/bolt.sqlite` of a Bolt project is **demo data**
  (Faker). Use a production dump.
- **Dates have no timezone.** The Bolt config usually leaves it unset, so the
  server's PHP default applies. Evidence: phpMyAdmin's "Generation Time" in
  the dump header against the file time.
- **Plain text fields are stored HTML-escaped** (`&amp;`) in `text` and
  `textarea` fields; HTML fields are not. Unescape plain text, or Zotonic
  escapes it twice.
- **Locales** can be `nl_NL`: map to the main language (`nl`).
- Values are usually **wrapped in a list** (`["x"]`).
- **Field meaning is site-specific:** the rating was stored ×10 (80 = 8.0),
  with one odd value (73). Look at the value distribution of every special
  field before mapping it.
- **Taxonomy slugs can be misspelt and duplicated** (`stragety-games` and
  `strategy-games`, `expanions`). Map both to one resource; keep both old
  paths.
- **Held and draft records** exist. Import them unpublished. Bolt's public
  API may expose them on the old site until it is switched off.
- **Videos can differ per language.** Keep one video resource per language.
  Use only the canonical YouTube/Vimeo URL, never Bolt's embed HTML.
- **Photos contain GPS positions** in EXIF; `mod_media_exif` copies them to
  the resource, where the API can read them. The import removes them.
- **The homepage body may start with an `<h1>`** that the template already
  shows.
- **An empty slug** (Lotte's linktree) means the URL `/<contenttype>/`.
- Check whether texts contain `<img>`, `<iframe>` or links to `/files/`:
  Lotte's had none, another site may.
- The final import downloads images from the old site, so it must run
  **before the domain moves** to Zotonic.

## Zotonic pitfalls

- **`/page/<slug>`**: Bolt's pages content type uses it, and Zotonic's
  `page` rule matches it before any redirect lookup. Use
  `{id, "^[0-9]+$"}` in the site's `page` rules.
- **Unprefixed old URLs** redirect to the site's default language, not the
  browser's. Lotte's unprefixed URLs were English; accepted.
- `z_datamodel` does not remember deleted resources; `rsc_gone` does
  (`deletion_reason`).
- `manage_schema` only runs on install or when `-mod_schema` goes up.
- New code is not always loaded: `apps_user` is built by Zotonic
  (`z:m()`), and `c:l(Module)` loads a module by hand. A new template
  folder needs `zotonic_fileindexer:flush()` and
  `z_module_indexer:reindex(Context)`.
- `define_custom_pivot` cannot parse `numeric(3,1)`; use `real`.
- Templates: `search.result|first`, not `search|first`;
  `{% if search.result %}`, not `{% if search %}`;
  `id.prop|translation:"en"` for a language that may be missing.
- **Admin uploads:** the upload belongs to the page's websocket process,
  so Zotonic does not delete it when a background job is done: delete it
  yourself. Uploads are world-readable files in `/tmp`. A large upload
  sometimes fails with `file_incomplete` (a race in `mod_fileuploader`).
- The `.pot` scanner skips texts inside `receive` and `try`.
- In Erlang `re`, `$` also matches before a final newline: use `\z` when
  checking input.
- Dialyzer: a map type with only `:=` keys allows no other keys.
- `rebar3` prints its warnings with box-drawing characters: grep for
  "warning", not for the box character.

## Security habits

- `chmod 600` the dump, and keep `legacy/db/` in `.gitignore` before the
  first commit.
- Export only the content tables when possible.
- No atoms from dump data; names are binaries.
- Never show dump text in errors: parse errors give a byte offset.
- Downloads only from the configured `files_url`, file paths checked.
