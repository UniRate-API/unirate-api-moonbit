///|
/// Version of this client. Sent in the `User-Agent` header.
pub const VERSION : String = "0.1.0"

///|
/// Default UniRate API base URL.
pub const DEFAULT_BASE_URL : String = "https://api.unirateapi.com"

///|
/// Errors raised by the UniRate client.
///
/// - `InvalidRequest`: HTTP 400 (bad parameters, e.g. a malformed date)
/// - `Authentication`: HTTP 401 (missing or invalid API key)
/// - `InvalidCurrency`: HTTP 404 (unknown currency or no data)
/// - `RateLimit`: HTTP 429
/// - `Api(status, message)`: 403 (Pro plan required), 503 and any other status
/// - `Transport(message)`: network failure, timeout or an unreadable response
#derive(Debug, Eq)
pub(all) suberror UnirateError {
  InvalidRequest(String)
  Authentication(String)
  InvalidCurrency(String)
  RateLimit(String)
  Api(Int32, String)
  Transport(String)
}

///|
/// HTTP transport: takes a full URL and request headers, returns
/// `(status code, response body)`. Inject your own for tests or proxies.
pub(all) struct Transport {
  get : async (String, Map[String, String]) -> (Int32, String)
}

///|
/// The default transport, built on `moonbitlang/core/async/http`.
pub fn default_transport() -> Transport {
  { get: http_get, }
}

///|
async fn http_get(
  url : String,
  headers : Map[String, String],
) -> (Int32, String) {
  let h : Map[@http.CaseInsensitiveString, String] = Map([])
  for k, v in headers {
    h[@http.CaseInsensitiveString(k)] = v
  }
  let (response, body) = @http.get(url, headers=h)
  (response.code, body.text())
}

///|
/// UniRate API client.
pub struct Client {
  api_key : String
  base_url : String
  timeout_ms : Int32
  priv transport : Transport
}

///|
/// Create a client. Get a free API key at https://unirateapi.com.
pub fn Client::new(
  api_key : String,
  base_url~ : String = DEFAULT_BASE_URL,
  timeout_ms~ : Int32 = 30000,
  transport? : Transport,
) -> Client {
  let base_url = if base_url.has_suffix("/") {
    base_url.clamped_view(end=base_url.length() - 1).to_owned()
  } else {
    base_url
  }
  {
    api_key,
    base_url,
    timeout_ms,
    transport: match transport {
      Some(t) => t
      None => default_transport()
    },
  }
}

///|
/// One VAT entry from `/api/vat/rates`.
#derive(Debug, Eq)
pub(all) struct VatRate {
  country_code : String
  country_name : String
  vat_rate : Double
}

///|
/// Historical data coverage of one currency (`/api/historical/limits`).
#derive(Debug, Eq)
pub(all) struct CurrencyLimit {
  earliest_date : String
  latest_date : String
  total_days : Int32
}

///|
/// Response of `/api/historical/limits`.
#derive(Debug, Eq)
pub(all) struct HistoricalLimits {
  total_currencies : Int32
  currencies : Map[String, CurrencyLimit]
}

// ---------------------------------------------------------------------------
// Pure helpers (no I/O). Public so they can be reused and unit-tested.
// ---------------------------------------------------------------------------

///|
/// Percent-encode a query-string component (RFC 3986 unreserved set kept).
pub fn encode_component(s : String) -> String {
  let hex = "0123456789ABCDEF"
  let sb = StringBuilder()
  for b in @utf8.encode(s) {
    let c = b.to_int()
    if (c >= 'A'.to_int() && c <= 'Z'.to_int()) ||
      (c >= 'a'.to_int() && c <= 'z'.to_int()) ||
      (c >= '0'.to_int() && c <= '9'.to_int()) ||
      c == '-'.to_int() ||
      c == '_'.to_int() ||
      c == '.'.to_int() ||
      c == '~'.to_int() {
      sb.write_char(Int32::unsafe_to_char(c))
    } else {
      sb.write_char('%')
      sb.write_char(hex[c / 16].unsafe_to_char())
      sb.write_char(hex[c % 16].unsafe_to_char())
    }
  }
  sb.to_string()
}

///|
/// Build the full request URL for `path` with `api_key` and `params`.
pub fn Client::build_url(
  self : Client,
  path : String,
  params : Array[(String, String)],
) -> String {
  let sb = StringBuilder()
  sb.write_string(self.base_url)
  sb.write_string(path)
  sb.write_string("?api_key=")
  sb.write_string(encode_component(self.api_key))
  for p in params {
    let (k, v) = p
    sb.write_char('&')
    sb.write_string(encode_component(k))
    sb.write_char('=')
    sb.write_string(encode_component(v))
  }
  sb.to_string()
}

///|
/// Map an HTTP status to a `UnirateError`. 2xx returns normally.
pub fn check_status(status : Int32, body : String) -> Unit raise UnirateError {
  if status >= 200 && status < 300 {
    return
  }
  match status {
    400 => raise InvalidRequest("Invalid request parameters")
    401 => raise Authentication("Missing or invalid API key")
    403 => raise Api(403, "Endpoint requires a Pro subscription")
    404 => raise InvalidCurrency("Currency not found or no data available")
    429 => raise RateLimit("Rate limit exceeded")
    503 => raise Api(503, "Service unavailable")
    _ => raise Api(status, body)
  }
}

///|
/// Parse a response body into a JSON object.
pub fn parse_object(body : String) -> Map[String, Json] raise UnirateError {
  let json = @json.parse(body) catch {
    _ => raise Transport("invalid JSON in response")
  }
  match json {
    Object(m) => m
    _ => raise Transport("expected a JSON object in response")
  }
}

///|
/// Read a rate value. The API sends numbers, older docs show strings: accept both.
fn to_double(json : Json, field : String) -> Double raise UnirateError {
  match json {
    Number(n, ..) => n
    String(s) =>
      match (Some(@json.parse(s)) catch { _ => None }) {
        Some(Number(n, ..)) => n
        _ => raise Transport("field \"\{field}\" is not a number")
      }
    _ => raise Transport("field \"\{field}\" is not a number")
  }
}

///|
fn field(obj : Map[String, Json], name : String) -> Json raise UnirateError {
  match obj.get(name) {
    Some(v) => v
    None => raise Transport("missing field \"\{name}\" in response")
  }
}

///|
fn number_field(
  obj : Map[String, Json],
  name : String,
) -> Double raise UnirateError {
  to_double(field(obj, name), name)
}

///|
fn string_field(
  obj : Map[String, Json],
  name : String,
) -> String raise UnirateError {
  match field(obj, name) {
    String(s) => s
    _ => raise Transport("field \"\{name}\" is not a string")
  }
}

///|
fn as_object(
  json : Json,
  name : String,
) -> Map[String, Json] raise UnirateError {
  match json {
    Object(m) => m
    _ => raise Transport("field \"\{name}\" is not an object")
  }
}

///|
fn number_map(
  obj : Map[String, Json],
  name : String,
) -> Map[String, Double] raise UnirateError {
  let out : Map[String, Double] = Map([])
  for k, v in as_object(field(obj, name), name) {
    out[k] = to_double(v, k)
  }
  out
}

///|
fn parse_vat(json : Json) -> VatRate raise UnirateError {
  let o = as_object(json, "vat")
  {
    country_code: string_field(o, "country_code"),
    country_name: string_field(o, "country_name"),
    vat_rate: number_field(o, "vat_rate"),
  }
}

///|
fn amount_str(amount : Double) -> String {
  amount.to_string()
}

// ---------------------------------------------------------------------------
// Requests
// ---------------------------------------------------------------------------

///|
/// Send a GET and return the raw body (status already checked).
/// Use `format` = "xml", "csv" or "tsv" for non-JSON output, `callback` for JSONP.
pub async fn Client::get_raw(
  self : Client,
  path : String,
  params : Array[(String, String)],
  format? : String,
  callback? : String,
) -> String {
  let params = params.copy()
  if format is Some(f) {
    params.push(("format", f))
  }
  if callback is Some(c) {
    params.push(("callback", c))
  }
  let url = self.build_url(path, params)
  let headers : Map[String, String] = {
    "Accept": "application/json",
    "User-Agent": "unirate-moonbit/\{VERSION}",
  }
  let (status, body) = @async.with_timeout(self.timeout_ms, () => {
    (self.transport.get)(url, headers)
  }) catch {
    e => raise Transport(e.to_string())
  }
  check_status(status, body)
  body
}

///|
async fn Client::get_json(
  self : Client,
  path : String,
  params : Array[(String, String)],
) -> Map[String, Json] {
  parse_object(self.get_raw(path, params))
}

///|
/// Current rate from `base` (default USD) to `to`.
pub async fn Client::get_rate(
  self : Client,
  to : String,
  base~ : String = "USD",
) -> Double {
  let obj = self.get_json("/api/rates", [
    ("from", base.to_upper()),
    ("to", to.to_upper()),
  ])
  number_field(obj, "rate")
}

///|
/// All current rates for `base` (default USD).
pub async fn Client::get_rates(
  self : Client,
  base~ : String = "USD",
) -> Map[String, Double] {
  let obj = self.get_json("/api/rates", [("from", base.to_upper())])
  number_map(obj, "rates")
}

///|
/// Convert `amount` (default 1) from `base` (default USD) to `to`.
pub async fn Client::convert(
  self : Client,
  to : String,
  amount~ : Double = 1.0,
  base~ : String = "USD",
) -> Double {
  let obj = self.get_json("/api/convert", [
    ("from", base.to_upper()),
    ("to", to.to_upper()),
    ("amount", amount_str(amount)),
  ])
  number_field(obj, "result")
}

///|
/// Supported currency codes.
pub async fn Client::get_supported_currencies(self : Client) -> Array[String] {
  let obj = self.get_json("/api/currencies", [])
  match field(obj, "currencies") {
    Array(items) =>
      items.map(j => {
        match j {
          String(s) => s
          _ => raise Transport("currency code is not a string")
        }
      })
    _ => raise Transport("field \"currencies\" is not an array")
  }
}

///|
/// Historical rate (amount 1) or converted amount on `date` (YYYY-MM-DD). Pro plan.
pub async fn Client::get_historical_rate(
  self : Client,
  date : String,
  to : String,
  amount~ : Double = 1.0,
  base~ : String = "USD",
) -> Double {
  let obj = self.get_json("/api/historical/rates", [
    ("date", date),
    ("from", base.to_upper()),
    ("to", to.to_upper()),
    ("amount", amount_str(amount)),
  ])
  if obj.contains("result") {
    number_field(obj, "result")
  } else {
    number_field(obj, "rate")
  }
}

///|
/// All historical rates (or converted amounts) for `base` on `date`. Pro plan.
pub async fn Client::get_historical_rates(
  self : Client,
  date : String,
  amount~ : Double = 1.0,
  base~ : String = "USD",
) -> Map[String, Double] {
  let obj = self.get_json("/api/historical/rates", [
    ("date", date),
    ("from", base.to_upper()),
    ("amount", amount_str(amount)),
  ])
  if obj.contains("results") {
    number_map(obj, "results")
  } else {
    number_map(obj, "rates")
  }
}

///|
/// Convert `amount` from `base` to `to` at the rate of `date`. Pro plan.
pub async fn Client::convert_historical(
  self : Client,
  amount : Double,
  base : String,
  to : String,
  date : String,
) -> Double {
  self.get_historical_rate(date, to, amount~, base~)
}

///|
/// Daily rates between two dates: date -> currency -> rate. Pro plan.
pub async fn Client::get_time_series(
  self : Client,
  start_date : String,
  end_date : String,
  amount~ : Double = 1.0,
  base~ : String = "USD",
  currencies? : Array[String],
) -> Map[String, Map[String, Double]] {
  let params = [
    ("start_date", start_date),
    ("end_date", end_date),
    ("base", base.to_upper()),
    ("amount", amount_str(amount)),
  ]
  if currencies is Some(list) && list.length() > 0 {
    params.push(("currencies", list.map(c => c.to_upper()).join(",")))
  }
  let obj = self.get_json("/api/historical/timeseries", params)
  let out : Map[String, Map[String, Double]] = Map([])
  for day, rates in as_object(field(obj, "data"), "data") {
    let m : Map[String, Double] = Map([])
    for code, v in as_object(rates, day) {
      m[code] = to_double(v, code)
    }
    out[day] = m
  }
  out
}

///|
/// Historical data coverage per currency. Pro plan.
pub async fn Client::get_historical_limits(self : Client) -> HistoricalLimits {
  let obj = self.get_json("/api/historical/limits", [])
  let currencies : Map[String, CurrencyLimit] = Map([])
  for code, v in as_object(field(obj, "currencies"), "currencies") {
    let o = as_object(v, code)
    currencies[code] = {
      earliest_date: string_field(o, "earliest_date"),
      latest_date: string_field(o, "latest_date"),
      total_days: number_field(o, "total_days").to_int(),
    }
  }
  {
    total_currencies: number_field(obj, "total_currencies").to_int(),
    currencies,
  }
}

///|
/// VAT rates of all supported countries, keyed by ISO 3166 alpha-2 code.
pub async fn Client::get_vat_rates(self : Client) -> Map[String, VatRate] {
  let obj = self.get_json("/api/vat/rates", [])
  let out : Map[String, VatRate] = Map([])
  for code, v in as_object(field(obj, "vat_rates"), "vat_rates") {
    out[code] = parse_vat(v)
  }
  out
}

///|
/// VAT rate of one country (ISO 3166 alpha-2, e.g. "DE").
pub async fn Client::get_vat_rate(self : Client, country : String) -> VatRate {
  let obj = self.get_json("/api/vat/rates", [("country", country.to_upper())])
  parse_vat(field(obj, "vat_data"))
}
