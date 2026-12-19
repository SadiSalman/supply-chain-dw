// Power Query (M) - paste each query into Home > Transform data > New Source > Blank Query > Advanced Editor.
// Replace the server name once, in the parameter query `p_server`. Use Import mode (180k rows is small).

// ---- Query: p_server (Parameter: Text) --------------------------------------
// "localhost"  meta [IsParameterQuery=true, Type="Text", IsParameterQueryRequired=true]

// ---- Query: fact_order_items ----------------------------------------------------
let
    Source = Sql.Database(p_server, "SupplyChainDW"),
    Fact   = Source{[Schema = "gold", Item = "fact_order_items"]}[Data],
    Typed  = Table.TransformColumnTypes(Fact, {
                {"order_item_id", Int64.Type}, {"order_id", Int64.Type},
                {"customer_key", Int64.Type}, {"product_key", Int64.Type},
                {"geography_key", Int64.Type}, {"shipping_key", Int64.Type},
                {"order_status_key", Int64.Type},
                {"order_date_key", Int64.Type}, {"ship_date_key", Int64.Type},
                {"gross_sales", Currency.Type}, {"net_sales", Currency.Type},
                {"discount_amount", Currency.Type}, {"profit_amount", Currency.Type},
                {"discount_rate", type number}, {"profit_ratio", type number}})
in
    Typed

// ---- Query: dim_customers -----------------------------------------------------------
// let Source = Sql.Database(p_server, "SupplyChainDW"),
//     D = Source{[Schema="gold", Item="dim_customers"]}[Data] in D

// ---- Query: dim_products, dim_geography, dim_shipping, dim_order_status ----------------
// Same pattern: Source{[Schema = "gold", Item = "<view name>"]}[Data]

// ---- Query: dim_date (adds a sort column and keeps full_date as Date) ----------------------
let
    Source = Sql.Database(p_server, "SupplyChainDW"),
    D      = Source{[Schema = "gold", Item = "dim_date"]}[Data],
    Typed  = Table.TransformColumnTypes(D, {{"full_date", type date}, {"date_key", Int64.Type}})
in
    Typed
