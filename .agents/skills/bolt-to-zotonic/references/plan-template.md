# Plan template

Two files in the site's `doc/`:

- `plan.md`: the **current state** only. Change it when a decision changes;
  keep it short (a few thousand tokens), because every session reads it.
- `iterations.md`: the **log**. Add what each iteration built, found and
  decided under its own heading. Read it only for the background of a
  decision.

```markdown
# <Site>: from Bolt to Zotonic

This file is the current state of the move of <domain> from Bolt
<version> to a Zotonic site. Change it when a decision changes. What each
iteration built and found is in [iterations.md](iterations.md).
<Is the go-live part of this plan, or done by hand?>

## How we work

Each iteration: agree the scope, build and check it, commit
`Iteration N: …`, review it (changes in `Iteration N review: …` commits),
then move on. Update this file and `iterations.md` in the same commit.
Commits are local only. One session per iteration.

## Sources

| Source | Location | Use |
|---|---|---|
| Bolt project | `legacy/<bolt-project>/` (ignored by git) | Content model, templates, CSS, translations |
| Production dump | `legacy/db/<dump>.sql` (ignored by git, chmod 600) | The import |
| Live sitemap | `legacy/old-sitemap.xml` | Old URLs to keep, and their test |

Content in the dump (`mod_import_bolt:summary/1`): <counts per content type
and status, locales>.

## Decisions

- **Languages:** <default>, <others>. Bolt locales: <…>.
- **Timezone of Bolt's dates:** <…> (evidence: <…>).
- **URLs:** standard Zotonic URLs; old Bolt paths give a 301 through
  `alternative_uris` (`mod_alternative_uris`).
- **Design:** <keep the Bolt theme first / new design>.
- **Images:** from <files_url>, out of git.
- <Special fields, for example a rating stored ×10.>

## Content model

| Bolt | Zotonic |
|---|---|
| `<contenttype>` (<count>) | Category `<category>`; fields: <…> |
| `<taxonomy>` | <keywords / existing resources> |
| `menu.yaml` | `main_menu` |
| Skipped | <demo content, unused types> |

## Old URLs

- Bolt routes: <`/{contenttype}/{slug}`, plural and singular; locale prefix?>
- `singular_slugs`: <…>; `viewless`: <…>
- Fixed routes and listings mapped to the site's pages: <…>
- Unprefixed URLs go to the default language: <accepted?>

## How it works now

<Import command and options, front-end build, special templates, admin
customizations: what someone continuing the work needs to know.>

## Iterations

| # | Iteration | Check | Status |
|---|---|---|---|
| 0 | Plan, legacy files, dump summary | Summary matches | |
| 1 | Site skeleton | Site runs, admin, languages | |
| 2 | Datamodel | Resource by hand in the admin | |
| 3 | Mapping and import of texts | Counts; second import changes nothing | |
| 4 | Media | Media report, spot checks | |
| 5 | Old URLs | `check-old-urls.sh`: all 301 | |
| 6 | <page type> | Side by side with the live site | |
| … | Translations, SEO, consent | Wording, meta tags, sitemap | |
| … | Admin for editors | An editor's change survives an import | |
| … | Final check | Reinstall + import, all checks, reviews | |

## Open questions

- [ ] <…>

## Go-live notes

- The final import runs before the domain moves (images come from the old
  site).
- Production config: `{environment, production}`, admin password, no
  `mod_development`, HTTPS, `hostalias` for <www.…>.
- <Analytics ID> on production only.
- Switch off Bolt's API; submit the new sitemap; check the old URLs on
  production.

## Security notes

- The dump holds <users / tokens?>: chmod 600, ignored by git, deleted after
  the go-live.
```

And `iterations.md`:

```markdown
# <Site>: iteration log

The history of the migration. The current state is in [plan.md](plan.md).

## Iteration 0: plan and dump summary

- <What was built, what was found, numbers, what was decided and why.>
```
