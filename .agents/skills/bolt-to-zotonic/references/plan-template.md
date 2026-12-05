# Plan template

Copy to `apps_user/<site>/doc/plan.md` and fill in during the intake. Keep
it the current state: change it when a decision changes, and add what each
iteration found under its own heading.

```markdown
# <Site>: from Bolt to Zotonic

This file tracks the move of <domain> from Bolt <version> to a Zotonic site.
It is the current state of the plan: change it when a decision changes.
<Is the go-live part of this plan, or done by hand?>

## How we work

Each iteration: agree the scope, build and check it, commit
`Iteration N: …`, review it (changes in `Iteration N review: …` commits,
with this file), then move on. Commits are local only.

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
