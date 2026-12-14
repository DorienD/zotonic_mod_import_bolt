# zotonic_mod_import_bolt

Import content from a [Bolt CMS](https://boltcms.io) 3, 4 or 5 site into
Zotonic: content with its translations, taxonomies, relations, images,
videos and the old URLs.

| Bolt | Status |
|---|---|
| 4 | Used for a full migration (Lotte Speelt, 4.2.6) |
| 5 | Same database layout as Bolt 4; a 5.1 dump reads correctly |
| 3 | Reads (tested with a 3.7.2 dump); no full migration yet |

The version is recognised from the tables in the dump.

## Input

A MySQL dump of the Bolt database, from phpMyAdmin or `mysqldump` (with or
without column lists). MySQL itself is not needed.

Only the content tables are read. All other statements, including the user,
token and log tables, are skipped without collecting their values. A parse
error reports a byte offset, never an excerpt of the dump.

- Bolt 4 and 5: `bolt_content`, `bolt_field`, `bolt_field_translation`,
  `bolt_taxonomy`, `bolt_taxonomy_content`, `bolt_relation` and
  `bolt_media`.
- Bolt 3: one table per content type (recognised by its columns `id`,
  `slug`, `datecreated`, `datechanged`, `datepublish` and `status`), and
  `bolt_field_value`, `bolt_taxonomy` and `bolt_relations`.

A full dump also contains user accounts, password hashes and tokens. Export
only the content tables when you can (for example
`mysqldump bolt bolt_content bolt_field bolt_field_translation bolt_taxonomy
bolt_taxonomy_content bolt_relation bolt_media` for Bolt 4 and 5). Keep the
dump out of git and delete it when the import is done.

### Bolt 3

Bolt 3 stores content differently; the reader turns it into the same
records as Bolt 4, so the mapping and the import work the same:

- Each content type has its own table, with a column per field. Ids are
  numbered per content type, so an item's `key` is `{ContentType, Id}`
  (the id for Bolt 4 and 5); relations and the `names` of the mapping use
  this key.
- Values are not translated. They get the import's `default_locale` (for
  example `<<"nl_NL">>`). Plain text is not HTML-escaped, as in Bolt 4.
- Repeater and block fields (`bolt_field_value`) become a field of type
  `repeater` with a `set` child per item.
- Images are `{"file": …}` JSON, videos oEmbed JSON; both work with
  `import_bolt_map:image/2` and `embeds/2`. Select fields refer to items as
  `<<"nieuws/49">>`: `import_bolt_map:bolt3_key/1` gives the key.
- There is no media table. Routes are `/{contenttype}/{slug}` without a
  language prefix, as for Bolt 4.

## Checking a dump

In `bin/zotonic shell` (end the shell with Ctrl-D, not `q().`):

```erlang
mod_import_bolt:summary("/path/to/bolt.sql").
```

This gives the Bolt version (3, or 4 for Bolt 4 and 5) and the number of
content items per content type, status and locale. Options as a second
argument: `#{ prefix => <<"other_">> }` if the Bolt tables have another
prefix, `#{ locale => <<"nl_NL">> }` for the locale of Bolt 3 values.

`mod_import_bolt:read/1,2` returns the records themselves, see
`import_bolt_content` for their format.

## Importing

From the admin: **Admin › Imports › Bolt import**. Upload the dump, and
optionally check *Import items again that were deleted*. The import runs in
the background; a message with the counts appears on the page when it is
done, and the result is logged. The import log on the panel shows when the
last ten imports started and finished, with their counts, and updates while
the page is open. Only one import runs at a time per site.
The uploaded file is deleted when the import is done. The admin panel takes
its options from the site (see "Site mapping").

From `bin/zotonic shell`, as administrator:

```erlang
m_import_bolt:import("/path/to/bolt.sql", #{ timezone => <<"Europe/Amsterdam">> },
                     z_acl:sudo(z:c(mysite))).
```

How it works:

- Each Bolt item becomes a resource named `bolt_<contenttype>_<id>`, each
  taxonomy term a keyword named `bolt_<taxonomytype>_<slug>`, unless the
  site mapping chooses other names. Imported resources can be deleted
  (`is_protected` is false).
- Running the import again updates what changed in Bolt and adds new items.
  A second run with the same dump changes nothing.
- Properties an editor changed in Zotonic are kept. For every imported
  property the import keeps a hash of the value as saved
  (`import_bolt_hashes`) and only overwrites a property while it still has
  that value.
- Items an editor deleted in Zotonic are not imported again. Use
  `reimport_deleted => true` to bring them back.
- Resources that another module installed (such as a site's named pages)
  are only updated when the site mapping returns `update_existing => true`.
  The first import then sets all mapped properties.
- Edges are only added, never removed. An edge an editor removed comes back
  on the next import.
- A Bolt field that is emptied keeps its old value in Zotonic.
- Media: images are downloaded from Bolt's `files` folder (option
  `files_url`) and checked to be images; YouTube and Vimeo videos become
  video embeds (Bolt's embed HTML is never used). Their metadata comes
  from the services' oEmbed APIs, as YouTube rate limits and Vimeo blocks
  fetches of the video pages (`import_bolt_oembed`); without an oEmbed
  answer Zotonic fetches the page. A medium is only fetched
  again when Bolt's source changes. The GPS position that `mod_media_exif`
  reads from photos is removed, unless `keep_image_location` is set.
- Files linked from texts (`<a href="/files/…">`, `<img src=…>`, also on
  the `site_hosts`) are imported as media named `bolt_file_<hash>` of their
  path, and the links point to `/media/inline/id/<name>`
  (`import_bolt_files`). Only images (no SVG), audio, video, PDF and office
  files are taken. A file that cannot be downloaded keeps its resource:
  upload the file there and the links work.
- Files are downloaded by the import itself (`import_bolt_download`), not
  with Zotonic's fetcher: that always sends an `Accept-Charset` header,
  which some web firewalls answer with a 404. A plain GET, at most 200 MB,
  no redirects; Zotonic still identifies the saved file.
- Downloads are paced (`download_pause`). A 429 or 503 waits for the
  server's `Retry-After` (at most two minutes) and is tried once more.
  After `max_download_failures` failures in a row the import stops
  downloading: a server that blocks the IP makes every download time out.
  The files it skipped are listed as `not_fetched` and fetched by the next
  import; a 404 is an error of that file only.
- Old URLs: see "Redirects" below.

The import does not save through `z_datamodel:manage/3` (as the WordPress
import does): `z_datamodel` keeps its record of installed values escaped
once more than the database, so texts with `&` or an apostrophe would count
as changed by an editor and would never be updated again.

Options:

| Option | Default | Meaning |
|---|---|---|
| `timezone` | `<<"UTC">>` | Timezone of Bolt's dates (Bolt stores them without one) |
| `default_locale` | `<<"en">>` | Bolt's default locale, for fields that are not translated |
| `categories` | `#{}` | Bolt content type to Zotonic category, for example `#{ <<"entries">> => <<"article">> }`; default `text` |
| `reimport_deleted` | `false` | Import items again that were deleted in Zotonic |
| `files_url` | `undefined` | Base URL of Bolt's `files` folder, for example `<<"https://example.com/files/">>`; images are only imported when set |
| `keep_image_location` | `false` | Keep the GPS position of photos |
| `site_hosts` | `[]` | Hosts of the old site, such as `<<"www.example.com">>`: absolute links to its `files` folder in texts are imported too |
| `download_pause` | `0` | Milliseconds to wait before each file download from `files_url`; use 1000 or more for a live server that may block the importing IP |
| `max_download_failures` | `5` | Stop downloading after this many failures in a row (timeouts, 5xx, 429); `0` never stops |
| `singular_slugs` | `#{}` | Singular slug of content types and taxonomies, for example `#{ <<"reviews">> => <<"review">>, <<"categories">> => <<"category">> }` (from `contenttypes.yaml` and `taxonomy.yaml`) |
| `viewless` | `[]` | Content types with `viewless: true` in Bolt; they get no old paths |
| `prefix` | `<<"bolt_">>` | Bolt table prefix |

By default the `image` field becomes a `depiction` named
`bolt_media_<bolt media id>`.

Standard fields: `title` (or `heading`), `teaser` (or `introduction`, as
plain text) to `summary`, `body` (or `content`, cleaned), status,
publication and creation dates, and the languages with text. Bolt stores
its plain text fields HTML-escaped (`&amp;`); they are unescaped. Taxonomy terms become `subject`
edges, Bolt relations `relation` edges. Bolt locales map to the main language
(`nl_NL` to `nl`).

`m_import_bolt:datamodel/3` builds the datamodel without changing anything,
to check a mapping first.

## Redirects

Enable `mod_alternative_uris` (Marc Worrell's module) to redirect old Bolt
URLs. The import writes the old paths of each item and taxonomy term to the
resource's `alternative_uris` property, one per line; the module redirects
them with a 301 to the resource's page URL. Editors see and can change them
in the **Advanced** panel. The lookup table is filled when the resource is
pivoted, so redirects start working a few minutes after an import.

- Items: `/<contenttype>/<slug>`, with the plural and the singular slug
  (Bolt serves both). An item without slug gets `/<contenttype>`. Viewless
  content types get none.
- Taxonomy terms: `/<taxonomy>/<slug>`, both slugs. A term linked to an
  existing resource only adds its paths with `update_existing => true`.
  Terms that map to the same resource add all their paths.
- Language prefixes: Bolt also served `/<locale>/<contenttype>/<slug>`.
  Zotonic's `mod_translation` removes the language prefix before the old
  path is looked up, and the redirect goes to the page in that language.
  Bolt URLs without prefix were in Bolt's default locale; Zotonic redirects
  them to the page in the site's default language (the browser's language
  is not used).

**Needs a fixed `mod_alternative_uris` (December 2026).** Older versions
read `alternative_uris` from the changed properties only, so any save that
did not change that property (such as an editor changing the title, or the
import saving its hashes) removed all redirects of the resource from the
lookup table. Use a version with the fix (pull request by Dorien).
- Slugs with other characters than letters, digits, `-`, `_`, `.` and `~`
  are left out; add their paths by hand.
- Listing pages (`/<contenttype>`, `/<taxonomy>`) and the homepage are not
  mapped: add their old paths to the site's own pages.

**Bolt's pages content type (`/page/<slug>`).** Zotonic only looks up old
paths when no dispatch rule matches. The standard `page` rule
(`/page/<id>`) also matches `/page/about`, looks for a resource *named*
`about` and gives a 404. Let the site's `page` rules accept only numeric ids:

```erlang
{page, ["page", {id, "^[0-9]+$"}],       controller_page, [ {template, {cat, "page.tpl"}} ]},
{page, ["page", {id, "^[0-9]+$"}, slug], controller_page, [ {template, {cat, "page.tpl"}} ]},
```

Zotonic builds page URLs with the numeric id, so nothing else changes.

## Site mapping

A site maps its own content types and fields by observing the notifications
in `include/mod_import_bolt.hrl`:

- `#import_bolt_options{}` (first): the options for an import from the admin,
  as `{ok, Options}`.
- `#import_bolt_resource{}` (first): the name and category of an item, or
  `skip`. Add `update_existing => true` to import into an existing resource
  that the site installed.
- `#import_bolt_taxonomy{}` (first): the resource of a taxonomy term. Without
  a category, the term links to an existing resource; add
  `update_existing => true` to also save the term's old paths there.
- `#import_bolt_props{}` (foldl): change the properties, edges and media
  of an item. Media are maps with `name`, `category`, `predicate`, `source`
  (`{image, Url}`, `{video, Url}` or `{document, Url}`, a PDF), `props` and optionally
  `update_existing`. The helpers in `import_bolt_map` read Bolt fields: `field/2`,
  `text/2` (translated text), `html/2` (translated HTML, cleaned of
  Redactor's `<span style>` and empty paragraphs), `html_text/2` (HTML as
  plain text), `value/2` (untranslated value) and `url/2` (only `http`,
  `https` and `mailto`), `image/2` (image URL in `files_url`), `file_url/2` (PDF URL in
  `files_url`, for `file` and `filelist` fields), `embeds/2`
  (videos per language) and `video_url/1`.

Example, in the site module:

```erlang
observe_import_bolt_resource(#import_bolt_resource{ content = #{ content_type := <<"reviews">>, id := Id } }, _Context) ->
    {ok, #{ name => <<"bolt_review_", (integer_to_binary(Id))/binary>>, category => <<"review">> }};
observe_import_bolt_resource(_, _Context) ->
    undefined.
```

## Playbook and checks

The skill [`bolt-to-zotonic`](.agents/skills/bolt-to-zotonic/SKILL.md) is
the playbook for a whole migration: intake questions, iterations, site
mapping, old URLs and checks, with the lessons from the first migration
(Lotte Speelt).

`import_bolt_check` has read-only checks for `bin/zotonic shell`:
`snapshot/1` and `changed/2` (a second import must change nothing),
`media_report/1`, and `write_page_paths/2` for the skill's
`scripts/check-pages.sh`. `scripts/check-old-urls.sh` checks every URL of
the old sitemap in every language form.

## Tests

From the Zotonic umbrella root:

```sh
./rebar3 eunit --module import_bolt_tests,import_bolt_map_tests
```

The tests use a small, made-up dump.
