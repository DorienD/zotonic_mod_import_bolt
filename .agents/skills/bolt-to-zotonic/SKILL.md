---
name: bolt-to-zotonic
description: Playbook for converting a Bolt CMS site (Bolt 3, 4 or 5) to a Zotonic site with zotonic_mod_import_bolt. Use when starting or continuing such a migration, planning its iterations, writing a site mapping, or checking an import, its media and the old URLs.
---

# Bolt to Zotonic

A playbook for moving a Bolt site to a Zotonic site in `apps_user/<site>`,
with this module (`zotonic_mod_import_bolt`) for the content. Based on the
Lotte Speelt migration; read
[the lessons](references/lessons-lottespeelt.md) once before starting.

This playbook builds on the Zotonic skills in the Zotonic repository's
`.agents/skills/`. Load the ones the iteration table names before starting
an iteration:

| Skill | For |
|---|---|
| `zotonic-coding` | Every Erlang change: site module, datamodel, mapping, dispatch rules |
| `zotonic-security` | Every iteration that touches input, templates or the import; the final review |
| `zotonic-template-creation` | Front-end templates, partials, catinclude |
| `zotonic-javascript` | Front-end JavaScript, wires, consent and embeds |
| `zotonic-translations` | `.po` files, Dutch action labels, the site's translation skill |
| `zotonic-development-tools` | Inspecting the running site, dispatch and template traces |
| `zotonic-module-documentation` | `-moduledoc` of the site module or changes to this module |
| `zotonic-module-porting` | Changes to this module's structure, or a new module |

**Start sessions from the Zotonic root** (the directory with `bin/zotonic`).
Only there are all these skills discoverable; from inside the module or the
site folder only this playbook is found.

## Bolt versions

| Bolt | Database | Support |
|---|---|---|
| 4.x | `bolt_content`, `bolt_field`, `bolt_field_translation`, … | Full migration done (Lotte Speelt, 4.2.6) |
| 5.x | Same content tables as Bolt 4 | Reads (checked with a 5.1 dump) |
| 3.x | One table per content type, `bolt_field_value`, `bolt_relations` | Reads (checked with a 3.7.2 dump) |

Find the version in the Bolt project's `composer.lock` (`bolt/core` for 4
and 5, `bolt/bolt` for 3); `mod_import_bolt:summary/1` also reports it
(3, or 4 for Bolt 4 and 5). The content model is in `config/bolt/` (Bolt 4
and 5) or `app/config/` (Bolt 3): `contenttypes.yaml`, `taxonomy.yaml`,
`menu.yaml`, and the routes.

### Bolt 3 sites

The reader turns a Bolt 3 dump into the same records as Bolt 4 (see the
module README, "Bolt 3"). What differs for the migration:

- Configuration in `app/config/`: `contenttypes.yml` (content type slugs,
  `singular_name`, `viewless`), `taxonomy.yml`, `menu.yml`, `routing.yml`
  (fixed routes such as `/doneer` that need `alternative_uris` on a page),
  and the `locale` in `config.yml` (use it as `default_locale`).
- No translations: one language per site.
- Items are keyed `{ContentType, Id}`; use `import_bolt_map:bolt3_key/1`
  for references in select fields (`<<"nieuws/49">>`).
- Repeaters (`repeater` field with `set` children) often hold structured
  data, such as performance dates: decide early whether they become
  properties, a list in the body, or resources of their own.
- Column fields have type `column`; their meaning comes from
  `contenttypes.yml`. Video ids can also be in separate columns
  (`video1_id`, `vimeo1`).
- Bolt 3 plain text is not HTML-escaped; the helpers know this.
- Check the dump for test entries in production data.

## Ground rules

- Work in small iterations. Each ends with a review by the user and a
  commit `Iteration N: …`; changes from the review go in separate
  `Iteration N review: …` commits. Commit locally; push only when asked.
- Keep a living plan ([template](references/plan-template.md)): the
  site's `doc/plan.md` holds only the current state (decisions, content
  model, how things work, open questions, one line per iteration);
  `doc/iterations.md` logs what each iteration built and found. Update both
  in the same commit as the code.
- Overrides go in the site; no changes in Zotonic core. Report core
  problems to the maintainers instead.
- The dump is sensitive: `chmod 600`, `legacy/db/` in `.gitignore` before
  the first commit, never shown in output. Ask for a dump of the content
  tables only.
- Explain decisions and trade-offs; ask the user when a choice is theirs.

## Intake

Ask before iteration 1, and write the answers in the plan:

1. Where are the Bolt project files and a **production** database dump?
   (A project's local SQLite is usually demo data.)
2. Languages: which, which is the default, and are texts translated in
   Bolt (`locales` in the content types)?
3. The timezone of Bolt's dates. Bolt stores them without one; the server
   default usually applies. phpMyAdmin's "Generation Time" in the dump
   header is a good clue.
4. Which content types and fields matter, and which are unused or demo?
   Special fields: numbers with a meaning (a rating ×10), dates, links,
   repeaters/collections, embeds.
5. Where are the images (`https://<site>/files/`), and does the old site
   stay online until the final import?
6. The live sitemap (save it now) and other URLs that must keep working.
7. Design: keep the old theme (markup and CSS) first, or a new design?
8. Analytics, consent, forms (newsletter, donations), third-party embeds.
9. Who does the go-live, and is it part of the plan?

## Iterations

A proven order. Merge or split as the site needs; agree the list with the
user first.

| # | Iteration | Check | Skills |
|---|---|---|---|
| 0 | Plan, legacy files in `legacy/` (ignored by git), dump summary | `mod_import_bolt:summary/1` matches the user's expectations | — |
| 1 | Site skeleton: config, modules, languages, bare `base.tpl`; enable `mod_import_bolt` and `mod_alternative_uris` | Site runs, admin login, language switch | coding, template-creation |
| 2 | Datamodel: categories, predicates, named pages, menu, config keys | A resource made by hand in the admin | coding, security |
| 3 | Site mapping and first import of texts (no media yet) | Counts per category match Bolt; second import changes nothing | coding, security, development-tools |
| 4 | Media: images and videos | Media report; spot checks per type | coding, security |
| 5 | Old URLs | Every sitemap URL in every language form gives a 301 | coding, development-tools |
| 6+ | Front end per page type, on the imported content | Side by side with the live site | template-creation, javascript, security |
| n-2 | Translations, SEO, sitemap, consent | Dutch wording, meta tags, sitemap | translations, template-creation, javascript |
| n-1 | Admin: what editors need to edit the new fields | An editor's change survives a new import | template-creation, coding |
| n | Final check: fresh reinstall and import, security and code review | All checks below | security, development-tools, module-documentation |

Skill names are short for `zotonic-<name>`.

Import early (iteration 3), so the front end is built on real content.
Fixtures are only for the site's own named pages (home, about, …) and for
tests; give them the same names the import uses, so the import updates them
(`update_existing`).

## Site mapping

Map the site's content types and fields in a support module
(`src/support/<site>_bolt.erl`) and observe the module's notifications in
the site module. See [the mapping template](references/site-mapping.md).

- Options: `timezone`, `default_locale`, `files_url`, `singular_slugs`
  (from the content types and taxonomies), `viewless`, `categories`.
- Use the helpers of `import_bolt_map` (`text/2`, `html/2`, `html_text/2`,
  `value/2`, `url/2`, `image/2`, `embeds/2`, `video_url/1`); they handle
  escaping, locales and wrapped values.
- Choose property names that Zotonic sanitizes correctly: `body*` for HTML,
  `summary` for plain text, `*_url` for links.
- Map taxonomy terms onto existing resources (with `update_existing`, so
  their old paths are added) or let the import make keywords.
- Named pages of the site: return their name with `update_existing => true`.
- Look at the value distribution of every special field in the dump first.
- Skip demo content and unused types explicitly (`skip`).

## Old URLs

Decided, do not research again:

- The import writes each item's old paths to `alternative_uris`;
  `mod_alternative_uris` gives a 301 to the page. It needs the fix of its
  pivot observer (pull request, December 2026); without it, any save
  removes the redirects.
- The site's `page` dispatch rules only accept numeric ids
  (`{id, "^[0-9]+$"}`), or Bolt's `/page/<slug>` never reaches the lookup.
- Zotonic removes the language prefix before the lookup: one path covers
  `/x`, `/nl/x` and `/en/x`. Unprefixed old URLs go to the default
  language.
- Listing pages (`/reviews`) and fixed routes go in the site's datamodel as
  `alternative_uris` of its own pages.
- Old image URLs (`/files/`, `/thumbs/`) are not redirected.
- Links to `files/` inside texts are imported: the file becomes a media
  resource and the link points to it (`import_bolt_files`). Set
  `site_hosts` for absolute links to the old site. Files missing from
  Bolt's `files/` keep an empty resource: list them for the editor.
- The production host aliases (`www.`) go in `hostalias`.

## Checks

Run these after every import iteration and in the final check. They find
real bugs; give the user numbers, not impressions.

On the node, with `scripts/node-eval.sh check.erl`:

```erlang
C = z_acl:sudo(z:c(site)),
Snap = import_bolt_check:snapshot(C),
{ok, _} = site_bolt:import("/path/to/dump.sql", C),
io:format("changed ~p~n", [import_bolt_check:changed(Snap, C)]),   % second run: []
io:format("media ~p~n", [import_bolt_check:media_report(C)]),
io:format("pages ~p~n", [import_bolt_check:write_page_paths("/tmp/paths.txt", C)]).
```

In a terminal:

```sh
scripts/check-pages.sh /tmp/paths.txt https://site.test:8443
scripts/check-old-urls.sh legacy/old-sitemap.xml https://site.test:8443 /nl /en
scripts/build-check.sh -e site_tests -d _build/default/lib/site/ebin
```

`build-check.sh` compiles, runs eunit and Dialyzer, and prints only
warnings, failures and totals (PLT in `~/.cache/zotonic/bolt.plt`).
Also: a fresh reinstall with import, a browser check at phone width, and
the security checklist of `zotonic-security`.

## Running code on the node

- `scripts/node-eval.sh script.erl` (or `-e 'Expr.'`) runs code on the
  node and prints only its output. Scripts are `file:script/1` files:
  records are not available, use tuples; print with `io:format/2`. Never
  end a node shell with `q()`: that stops the node.
- `apps_user` is built by Zotonic (`z:m()`); load a changed module with
  `c:l(Module)`. A new template folder needs
  `zotonic_fileindexer:flush()` and `z_module_indexer:reindex(Context)`.
- Long imports (media) take minutes: run them in a process that writes its
  result to a file, or from the admin panel.

## Working efficiently

Long sessions and noisy output cost the most. Keep the context small:

- **One session per iteration.** Start with "continue with iteration N of
  `doc/plan.md`"; the plan and this skill hold the context. Read
  `doc/iterations.md` only for the background of a decision.
- **Summaries before samples.** `mod_import_bolt:summary/1`, counts and the
  check scripts first; print a single item, field or row only when a count
  looks wrong. Never print whole records, field maps or dumps.
- **Quiet commands.** Use `node-eval.sh` and `build-check.sh` instead of the
  raw shell and rebar output; filter curl loops to counts and failures.
- **Read files in parts.** Get a module's outline first
  (`grep -n "^[a-z_]*(" file.erl`), then read only the functions you need.
- **Browser:** `find` and `read_page` for elements and text; screenshots at
  a reduced scale, or `zoom` on the part that matters.
- **Model and effort:** routine work (field mapping, translations, CSS) does
  not need the largest model or high effort; design decisions and reviews
  do.

## Go-live notes

Collect these in the plan, even when the go-live is done by hand:

- The final import must run before the domain moves (images come from the
  old site).
- Old servers block an IP after a burst of downloads. Import from the live
  site with `download_pause` (1000 ms or more); the import stops after
  `max_download_failures` failures in a row and the next run fetches the
  rest. Or ask the host to allow the importing IP, or import from a copy of
  `files/` with `download_pause => 0`.
- Production config: `{environment, production}`, a strong admin password,
  no `mod_development`, HTTPS, `hostalias`.
- Analytics IDs only on production.
- Switch off Bolt's public API (`/api`): it may show unpublished records.
- Submit the new sitemap; check the old URLs on production with
  `check-old-urls.sh`.
