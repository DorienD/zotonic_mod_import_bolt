%% @doc Tests for reading a Bolt 3 dump, with a small made-up dump in
%% mysqldump style (no column lists in the INSERT statements).
-module(import_bolt3_tests).

-include_lib("eunit/include/eunit.hrl").
-include_lib("zotonic_core/include/zotonic.hrl").

dump() ->
    <<"-- MySQL dump 10.13\n"
      "CREATE TABLE `bolt_pages` (\n"
      "  `id` int(11) NOT NULL AUTO_INCREMENT,\n"
      "  `slug` varchar(128) NOT NULL,\n"
      "  `datecreated` datetime NOT NULL,\n"
      "  `datechanged` datetime NOT NULL,\n"
      "  `datepublish` datetime DEFAULT NULL,\n"
      "  `datedepublish` datetime DEFAULT NULL,\n"
      "  `ownerid` int(11) DEFAULT NULL,\n"
      "  `status` varchar(32) NOT NULL,\n"
      "  `templatefields` longtext,\n"
      "  `title` varchar(256) DEFAULT NULL,\n"
      "  `body` longtext,\n"
      "  `image` longtext,\n"
      "  `video` longtext,\n"
      "  PRIMARY KEY (`id`)\n"
      ") ENGINE=InnoDB;\n"
      "INSERT INTO `bolt_pages` VALUES "
      "(1,'about','2020-08-20 17:03:11','2020-11-02 13:01:05','2020-08-20 17:02:41',NULL,1,'published','[]',"
      "'Nena & Otis','<p>About us</p>','{\\\"file\\\":\\\"2020-08/about-photo.jpg\\\"}',"
      "'{\\\"url\\\":\\\"https://youtu.be/b4jzSLRni9E\\\",\\\"html\\\":\\\"<iframe></iframe>\\\"}'),"
      "(2,'draft-page','2021-01-01 10:00:00','2021-01-01 10:00:00',NULL,NULL,1,'draft','[]','Draft',NULL,NULL,NULL);\n"
      "CREATE TABLE `bolt_shows` (\n"
      "  `id` int(11) NOT NULL,\n"
      "  `slug` varchar(128) NOT NULL,\n"
      "  `datecreated` datetime NOT NULL,\n"
      "  `datechanged` datetime NOT NULL,\n"
      "  `datepublish` datetime DEFAULT NULL,\n"
      "  `datedepublish` datetime DEFAULT NULL,\n"
      "  `ownerid` int(11) DEFAULT NULL,\n"
      "  `status` varchar(32) NOT NULL,\n"
      "  `templatefields` longtext,\n"
      "  `title` varchar(256) DEFAULT NULL,\n"
      "  `age` int(11) DEFAULT NULL\n"
      ");\n"
      "INSERT INTO `bolt_shows` VALUES (1,'supernova','2020-08-20 17:09:30','2021-03-11 09:17:25','2020-08-20 17:09:12',NULL,1,'published','[]','Supernova',10);\n"
      "CREATE TABLE `bolt_users` (\n"
      "  `id` int(11) NOT NULL,\n"
      "  `username` varchar(32) NOT NULL,\n"
      "  `password` varchar(128) NOT NULL,\n"
      "  `status` varchar(32) DEFAULT NULL\n"
      ");\n"
      "INSERT INTO `bolt_users` VALUES (1,'admin','$2y$10$secrethash;DROP TABLE x;','enabled');\n"
      "CREATE TABLE `bolt_authtoken` (`id` int(11), `token` varchar(128));\n"
      "INSERT INTO `bolt_authtoken` VALUES (1,'secret-token');\n"
      "CREATE TABLE `bolt_field_value` (\n"
      "  `id` int(11) NOT NULL,\n"
      "  `contenttype` varchar(64) NOT NULL,\n"
      "  `content_id` int(11) NOT NULL,\n"
      "  `name` varchar(64) NOT NULL,\n"
      "  `grouping` int(11) NOT NULL,\n"
      "  `block` varchar(64) DEFAULT NULL,\n"
      "  `fieldname` varchar(255) NOT NULL,\n"
      "  `fieldtype` varchar(255) NOT NULL,\n"
      "  `value_string` varchar(255) DEFAULT NULL,\n"
      "  `value_text` longtext,\n"
      "  `value_integer` int(11) DEFAULT NULL,\n"
      "  `value_float` double DEFAULT NULL,\n"
      "  `value_decimal` decimal(18,9) DEFAULT NULL,\n"
      "  `value_date` date DEFAULT NULL,\n"
      "  `value_datetime` datetime DEFAULT NULL,\n"
      "  `value_json_array` longtext,\n"
      "  `value_boolean` tinyint(1) NOT NULL\n"
      ");\n"
      "INSERT INTO `bolt_field_value` VALUES "
      "(10,'shows',1,'dates',1,NULL,'dates_location','text',NULL,'Haarlem & Co',NULL,NULL,NULL,NULL,NULL,'[]',0),"
      "(9,'shows',1,'dates',1,NULL,'dates_date','datetime',NULL,NULL,NULL,NULL,NULL,NULL,'2021-09-27 20:00:00','[]',0),"
      "(11,'shows',1,'dates',1,NULL,'dates_closed','checkbox',NULL,NULL,NULL,NULL,NULL,NULL,NULL,'[]',1),"
      "(3,'shows',1,'dates',0,NULL,'dates_date','datetime',NULL,NULL,NULL,NULL,NULL,NULL,'2020-12-07 00:00:00','[]',0),"
      "(4,'shows',1,'dates',0,NULL,'dates_closed','checkbox',NULL,NULL,NULL,NULL,NULL,NULL,NULL,'[]',0),"
      "(5,'pages',1,'blocks',0,'quote','quote_text','text',NULL,'Hello',NULL,NULL,NULL,NULL,NULL,'[]',0),"
      "(6,'pages',1,'blocks',0,'quote','quote_ref','select',NULL,NULL,NULL,NULL,NULL,NULL,NULL,'[\\\"shows/1\\\"]',0),"
      "(7,'pages',1,'blocks',1,'quote','quote_ref','select',NULL,'pages/2',NULL,NULL,NULL,NULL,NULL,'[]',0);\n"
      "CREATE TABLE `bolt_taxonomy` (\n"
      "  `id` int(11) NOT NULL,\n"
      "  `content_id` int(11) NOT NULL,\n"
      "  `contenttype` varchar(32) NOT NULL,\n"
      "  `taxonomytype` varchar(32) NOT NULL,\n"
      "  `slug` varchar(64) NOT NULL,\n"
      "  `name` varchar(64) DEFAULT NULL,\n"
      "  `sortorder` int(11) NOT NULL\n"
      ");\n"
      "INSERT INTO `bolt_taxonomy` VALUES (1,1,'pages','tags','theatre','Theatre',0),(2,1,'shows','tags','theatre','Theatre',0),(3,1,'shows','tags','youth',NULL,0);\n"
      "CREATE TABLE `bolt_relations` (\n"
      "  `id` int(11) NOT NULL,\n"
      "  `from_contenttype` varchar(32) NOT NULL,\n"
      "  `from_id` int(11) NOT NULL,\n"
      "  `to_contenttype` varchar(32) NOT NULL,\n"
      "  `to_id` int(11) NOT NULL\n"
      ");\n"
      "INSERT INTO `bolt_relations` VALUES (2,'pages',1,'pages',2),(1,'pages',1,'shows',1);\n"
      "CREATE TABLE `bolt_log_system` (`id` int(11), `message` varchar(1024), `ip` varchar(45));\n"
      "INSERT INTO `bolt_log_system` VALUES (1,'Logged in','192.0.2.1');\n">>.

data() ->
    {ok, Tables} = import_bolt_dump:parse(dump()),
    import_bolt_content:from_tables(Tables, #{ locale => <<"nl_NL">> }).

item(Key) ->
    hd([ C || #{ key := K } = C <- maps:get(content, data()), K =:= Key ]).

field(Name, Content) ->
    maps:get(Name, maps:get(fields, Content)).

tables_test() ->
    {ok, Tables} = import_bolt_dump:parse(dump()),
    ?assertEqual(
        lists:sort([ {content_type, <<"pages">>}, {content_type, <<"shows">>},
                     <<"field_value">>, <<"taxonomy">>, <<"relations">> ]),
        lists:sort([ K || {K, Rows} <- maps:to_list(Tables), Rows =/= [] ])),
    % Users, tokens and logs are never read.
    Text = iolist_to_binary(io_lib:format("~p", [ Tables ])),
    ?assertEqual(nomatch, binary:match(Text, [ <<"secret">>, <<"192.0.2.1">>, <<"admin">> ])).

content_test() ->
    #{ version := 3, content := Content, media := [] } = data(),
    ?assertEqual([ {<<"pages">>, 1}, {<<"pages">>, 2}, {<<"shows">>, 1} ],
                 [ K || #{ key := K } <- Content ]),
    Page = item({<<"pages">>, 1}),
    ?assertMatch(#{ id := 1, content_type := <<"pages">>, status := <<"published">>, author_id := 1,
                    created_at := {{2020, 8, 20}, {17, 3, 11}},
                    published_at := {{2020, 8, 20}, {17, 2, 41}},
                    depublished_at := undefined }, Page),
    % Meta columns are not fields; the slug is.
    ?assertEqual([ <<"blocks">>, <<"body">>, <<"image">>, <<"slug">>, <<"templatefields">>, <<"title">>, <<"video">> ],
                 lists:sort(maps:keys(maps:get(fields, Page)))),
    ?assertEqual(#{ <<"nl_NL">> => <<"Nena & Otis">> }, maps:get(values, field(<<"title">>, Page))).

repeater_test() ->
    Show = item({<<"shows">>, 1}),
    #{ type := <<"repeater">>, children := [ Item0, Item1 ] } = field(<<"dates">>, Show),
    ?assertMatch(#{ name := <<"item">>, type := <<"set">>, sortorder := 0 }, Item0),
    ?assertMatch(#{ sortorder := 1 }, Item1),
    Values = fun(#{ children := C }) -> [ {N, maps:get(<<"nl_NL">>, V, none)} || #{ name := N, values := V } <- C ] end,
    ?assertEqual([ {<<"dates_date">>, <<"2020-12-07 00:00:00">>}, {<<"dates_closed">>, false} ], Values(Item0)),
    ?assertEqual([ {<<"dates_date">>, <<"2021-09-27 20:00:00">>}, {<<"dates_location">>, <<"Haarlem & Co">>},
                   {<<"dates_closed">>, true} ], Values(Item1)),
    % Block fields: the set is named after the block; selects are lists.
    #{ children := [ Block, Block2 ] } = field(<<"blocks">>, item({<<"pages">>, 1})),
    ?assertMatch(#{ name := <<"quote">> }, Block),
    ?assertEqual([ {<<"quote_text">>, <<"Hello">>}, {<<"quote_ref">>, [ <<"shows/1">> ]} ], Values(Block)),
    % A select with one value is stored as text.
    ?assertEqual([ {<<"quote_ref">>, <<"pages/2">>} ], Values(Block2)).

taxonomy_relation_test() ->
    #{ taxonomies := Terms } = data(),
    ?assertEqual([ #{ id => 1, type => <<"tags">>, slug => <<"theatre">>, name => <<"Theatre">>, sortorder => 0 },
                   #{ id => 2, type => <<"tags">>, slug => <<"youth">>, name => <<"youth">>, sortorder => 0 } ],
                 Terms),
    ?assertEqual([ 1, 2 ], [ Id || #{ id := Id } <- maps:get(taxonomies, item({<<"shows">>, 1})) ]),
    % Relations in row order, as keys.
    ?assertEqual([ {<<"shows">>, 1}, {<<"pages">>, 2} ], maps:get(relations, item({<<"pages">>, 1}))).

summary_test() ->
    ?assertMatch(#{ version := 3, content := 3,
                    content_types := #{ <<"pages">> := 2, <<"shows">> := 1 },
                    statuses := #{ <<"published">> := 2, <<"draft">> := 1 },
                    taxonomy_types := #{ <<"tags">> := 2 },
                    relations := 2, media := 0 },
                 import_bolt_content:summary(data())).

%% The default mapping works on Bolt 3 records.
map_test_() ->
    {setup, fun import_bolt_map_tests:setup/0, [ fun map/0 ]}.

map() ->
    Opts = import_bolt_map:options(#{
        default_locale => <<"nl_NL">>,
        files_url => <<"https://example.com/files/">>,
        singular_slugs => #{ <<"pages">> => <<"page">> }
    }),
    Page = item({<<"pages">>, 1}),
    Props = import_bolt_map:props(Page, Opts),
    % Plain text is not unescaped: Bolt 3 stores it as typed.
    ?assertEqual(#trans{ tr = [ {nl, <<"Nena & Otis">>} ] }, maps:get(<<"title">>, Props)),
    ?assertEqual(#trans{ tr = [ {nl, <<"<p>About us</p>">>} ] }, maps:get(<<"body">>, Props)),
    ?assertEqual(<<"/page/about\n/pages/about">>, maps:get(<<"alternative_uris">>, Props)),
    ?assertEqual(<<"Nena & Otis">>, import_bolt_map:value(field(<<"title">>, Page), Opts)),
    ?assertMatch(#{ url := <<"https://example.com/files/2020-08/about-photo.jpg">>, filename := <<"2020-08/about-photo.jpg">> },
                 import_bolt_map:image(field(<<"image">>, Page), Opts)),
    % File names outside Bolt's safe characters are refused.
    ImageField = field(<<"image">>, Page),
    ?assertEqual(undefined, import_bolt_map:image(ImageField#{ values => #{ <<"nl_NL">> => #{ <<"file">> => <<"a b.jpg">> } } }, Opts)),
    ?assertEqual([ {<<"https://www.youtube.com/watch?v=b4jzSLRni9E">>, [ nl ]} ],
                 import_bolt_map:embeds(field(<<"video">>, Page), Opts)),
    Names = #{ {<<"shows">>, 1} => <<"show_1">>, {<<"pages">>, 2} => <<"page_2">>, {taxonomy, 1} => <<"theatre">> },
    ?assertEqual([ {<<"subject">>, <<"theatre">>}, {<<"relation">>, <<"show_1">>}, {<<"relation">>, <<"page_2">>} ],
                 import_bolt_map:edges(Page, Names, Opts)),
    ?assertEqual({<<"nieuws">>, 49}, import_bolt_map:bolt3_key(<<"nieuws/49">>)),
    ?assertEqual(undefined, import_bolt_map:bolt3_key(<<"nieuws/49\n">>)),
    ?assertEqual(undefined, import_bolt_map:bolt3_key(<<"">>)),
    ?assertEqual(undefined, import_bolt_map:bolt3_key(49)),
    ?assertEqual(#{ name => <<"bolt_shows_1">>, category => <<"text">> },
                 import_bolt_map:resource(item({<<"shows">>, 1}), Opts)).
