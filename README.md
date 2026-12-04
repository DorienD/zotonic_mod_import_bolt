# zotonic_mod_import_bolt

Import content from a [Bolt CMS](https://boltcms.io) 4 site into Zotonic.

Status: in development. Reading a dump and importing the standard fields
work; media, redirects and an admin panel follow.
Built and tested against Bolt 4.2.6. Bolt 3 uses a different database layout
and is not supported.

## Input

A MySQL dump of the Bolt database, from phpMyAdmin or `mysqldump` (with or
without column lists). MySQL itself is not needed.

Only the content tables are read: `bolt_content`, `bolt_field`,
`bolt_field_translation`, `bolt_taxonomy`, `bolt_taxonomy_content`,
`bolt_relation` and `bolt_media`. All other statements, including the user,
token and log tables, are skipped without collecting their values. A parse
error reports a byte offset, never an excerpt of the dump.

The dump still contains user accounts and password hashes. Keep it out of git
and delete it when the import is done.

## Checking a dump

In `bin/zotonic shell` (end the shell with Ctrl-D, not `q().`):

```erlang
mod_import_bolt:summary("/path/to/bolt.sql").
```

This gives the number of content items per content type, status and locale.
Use `#{ prefix => <<"other_">> }` as a second argument if the Bolt tables have
another prefix.

`mod_import_bolt:read/1,2` returns the records themselves, see
`import_bolt_content` for their format.

## Importing

In `bin/zotonic shell`, as administrator:

```erlang
m_import_bolt:import("/path/to/bolt.sql", #{ timezone => <<"Europe/Amsterdam">> },
                     z_acl:sudo(z:c(mysite))).
```

The import uses `z_datamodel`, like the WordPress import:

- Each Bolt item becomes a resource named `bolt_<contenttype>_<id>`, each
  taxonomy term a keyword named `bolt_<taxonomytype>_<slug>`. Imported
  resources can be deleted (`is_protected` is false).
- Running the import again updates what changed in Bolt and adds new items.
  A second run with the same dump changes nothing.
- Properties an editor changed in Zotonic are kept.
- Items an editor deleted in Zotonic are not imported again. Use
  `reimport_deleted => true` to bring them back.
- Edges are only added, never removed. An edge an editor removed comes back
  on the next import.

Options:

| Option | Default | Meaning |
|---|---|---|
| `timezone` | `<<"UTC">>` | Timezone of Bolt's dates (Bolt stores them without one) |
| `default_locale` | `<<"en">>` | Bolt's default locale, for fields that are not translated |
| `categories` | `#{}` | Bolt content type to Zotonic category, for example `#{ <<"entries">> => <<"article">> }`; default `text` |
| `reimport_deleted` | `false` | Import items again that were deleted in Zotonic |
| `prefix` | `<<"bolt_">>` | Bolt table prefix |

Standard fields: `title` (or `heading`), `teaser` (or `introduction`, as
plain text) to `summary`, `body` (or `content`), status, publication and
creation dates, and the languages with text. Taxonomy terms become `subject`
edges, Bolt relations `relation` edges. Bolt locales map to the main language
(`nl_NL` to `nl`).

`m_import_bolt:datamodel/3` builds the datamodel without changing anything,
to check a mapping first.

## Site mapping

A site maps its own content types and fields by observing the notifications
in `include/mod_import_bolt.hrl`:

- `#import_bolt_resource{}` (first): the name and category of an item, or
  `skip`.
- `#import_bolt_taxonomy{}` (first): the resource of a taxonomy term. Without
  a category, the term links to an existing resource.
- `#import_bolt_props{}` (foldl): change the properties and edges of an
  item. The helpers in `import_bolt_map` (`field/2`, `text/2`, `html_text/2`,
  `value/2`) read Bolt fields.

Example, in the site module:

```erlang
observe_import_bolt_resource(#import_bolt_resource{ content = #{ content_type := <<"reviews">>, id := Id } }, _Context) ->
    {ok, #{ name => <<"bolt_review_", (integer_to_binary(Id))/binary>>, category => <<"review">> }};
observe_import_bolt_resource(_, _Context) ->
    undefined.
```

## Tests

From the Zotonic umbrella root:

```sh
./rebar3 eunit --module import_bolt_tests,import_bolt_map_tests
```

The tests use a small, made-up dump.
