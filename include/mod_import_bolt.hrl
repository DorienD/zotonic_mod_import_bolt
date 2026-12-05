%% @doc Notifications sent by mod_import_bolt, so a site can map its own Bolt
%% content types and fields. All binaries; no atoms are made from Bolt data.

%% @doc The import options of the site, used by the admin import panel. Sent
%% with z_notifier:first/2. Return {ok, map()} with the options of
%% import_bolt_map:options/1, or undefined for the defaults.
-record(import_bolt_options, {}).

%% @doc Choose the resource for a Bolt content item. Sent with
%% z_notifier:first/2. Return:
%%   {ok, #{ name := binary(), category := binary() | atom() }}  import as this resource
%%   skip                                                         do not import the item
%%   undefined                                                    use the default mapping
-record(import_bolt_resource, {
    content :: map(),
    options :: map()
}).

%% @doc Choose the resource for a Bolt taxonomy term. Sent with
%% z_notifier:first/2. Return:
%%   {ok, #{ name := binary(), category := binary() | atom() }}  import as this resource
%%   {ok, #{ name := binary() }}                                  link to this existing resource
%%   {ok, #{ name := binary(), update_existing := true }}         link, and add the term's old
%%                                                                Bolt paths to the resource
%%   skip                                                         ignore the term
%%   undefined                                                    use the default mapping
-record(import_bolt_taxonomy, {
    taxonomy :: map(),
    options :: map()
}).

%% @doc Change the properties and edges of an imported item. Sent with
%% z_notifier:foldl/3. The accumulator is
%% #{ props := map(), edges := [ {Predicate :: binary() | atom(), ObjectName :: binary()} ] }.
%% `names' maps the `key' of Bolt content items (the id; `{ContentType, Id}'
%% for Bolt 3) and `{taxonomy, Id}' to the resource names chosen for them.
-record(import_bolt_props, {
    content :: map(),
    name :: binary(),
    category :: binary() | atom(),
    names :: #{ term() => binary() },
    options :: map()
}).
