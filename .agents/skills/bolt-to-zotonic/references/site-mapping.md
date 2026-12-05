# Site mapping template

A site maps its Bolt content in a support module and observes the
notifications of `include/mod_import_bolt.hrl` in its site module. Replace
`mysite`, the content types, categories and fields. A complete example is
Lotte Speelt's `apps_user/lottespeelt/src/support/lottespeelt_bolt.erl`.

## Site module

```erlang
-include_lib("zotonic_mod_import_bolt/include/mod_import_bolt.hrl").

-export([
    observe_import_bolt_options/2,
    observe_import_bolt_resource/2,
    observe_import_bolt_taxonomy/2,
    observe_import_bolt_props/3
]).

%% @doc Import options for the admin panel.
observe_import_bolt_options(#import_bolt_options{}, _Context) ->
    {ok, mysite_bolt:options()}.

%% @doc Name and category of a Bolt item, or skip.
observe_import_bolt_resource(#import_bolt_resource{ content = Content }, Context) ->
    mysite_bolt:resource(Content, Context).

%% @doc The resource of a Bolt taxonomy term.
observe_import_bolt_taxonomy(#import_bolt_taxonomy{ taxonomy = Taxonomy }, _Context) ->
    mysite_bolt:taxonomy(Taxonomy).

%% @doc Properties, edges and media of a Bolt item.
observe_import_bolt_props(#import_bolt_props{ content = Content, names = Names }, Acc, _Context) ->
    mysite_bolt:props(Content, Acc, Names).
```

Add `mod_import_bolt` and `mod_alternative_uris` to the site config and to
`-mod_depends`.

## Support module

```erlang
-module(mysite_bolt).

-export([ import/2, options/0, resource/2, taxonomy/1, props/3 ]).

-include_lib("zotonic_core/include/zotonic.hrl").

%% Bolt content type => Zotonic category. Types not listed are skipped.
-define(CATEGORIES, #{
    <<"pages">> => text,
    <<"news">> => news,
    <<"homepage">> => text
}).

%% Bolt items that update a named page of the site: {Type, Slug} => Name.
-define(NAMED, #{
    {<<"homepage">>, <<"home">>} => <<"page_home">>,
    {<<"pages">>, <<"about">>} => <<"page_about">>
}).

%% @doc Import from `bin/zotonic shell'.
import(Filename, Context) ->
    m_import_bolt:import(Filename, options(), Context).

options() ->
    #{
        timezone => <<"Europe/Amsterdam">>,
        default_locale => <<"nl">>,
        files_url => <<"https://www.example.com/files/">>,
        % From contenttypes.yaml (singular_slug) and taxonomy.yaml.
        singular_slugs => #{
            <<"pages">> => <<"page">>,
            <<"news">> => <<"newsitem">>,
            <<"categories">> => <<"category">>
        },
        viewless => [ <<"blocks">> ]
    }.

resource(#{ content_type := Type } = Content, _Context) ->
    case maps:find(Type, ?CATEGORIES) of
        {ok, Cat} ->
            Slug = import_bolt_map:value(import_bolt_map:field(<<"slug">>, Content), opts()),
            case maps:find({Type, Slug}, ?NAMED) of
                {ok, Name} ->
                    % A page installed by the site: let the import update it.
                    {ok, #{ name => Name, category => Cat, update_existing => true }};
                error ->
                    #{ name := Name } = import_bolt_map:resource(Content, opts()),
                    {ok, #{ name => Name, category => Cat }}
            end;
        error ->
            skip
    end.

%% Link the `categories' taxonomy to keywords the site installs itself, and
%% add their old paths. Other taxonomies use the default (new keywords).
taxonomy(#{ type := <<"categories">>, slug := Slug }) ->
    {ok, #{ name => <<"keyword_", Slug/binary>>, update_existing => true }};
taxonomy(_) ->
    undefined.

%% Start from the default properties (title, summary, body, dates,
%% publication, language, old paths) and add the site's own fields.
props(#{ content_type := <<"news">> } = Content, #{ props := Default } = Acc, _Names) ->
    Opts = opts(),
    Acc#{
        props => drop_undefined(Default#{
            <<"source_url">> => import_bolt_map:url(import_bolt_map:field(<<"source">>, Content), Opts),
            <<"body_extra">> => import_bolt_map:html(import_bolt_map:field(<<"extra">>, Content), Opts)
        })
    };
props(_Content, Acc, _Names) ->
    Acc.

opts() ->
    import_bolt_map:options(options()).

drop_undefined(Map) ->
    maps:filter(fun(_K, V) -> V =/= undefined end, Map).
```

## Notes

- The accumulator of `props/3` is `#{ props, edges, media }`. Media are
  maps with `name`, `category`, `predicate`, `source` (`{image, Url}` or
  `{video, Url}`), `props` and optionally `update_existing`. The default
  gives the `image` field as `depiction`; build your own with
  `import_bolt_map:image/2` and `embeds/2` for other fields or per-language
  videos.
- Named pages updated by the import: only set the properties Bolt really
  owns (texts), and leave titles and settings to the site's datamodel.
- Collections and sets are in `fields` as children of their field; see
  `import_bolt_content` for the record shape, and Lotte Speelt's
  `collection_edges/4` for a collection of references.
- Every name is a binary. Never make atoms from Bolt data.
- Test the mapping with `m_import_bolt:datamodel/3` (changes nothing) and
  eunit tests on a made-up dump in the site.
