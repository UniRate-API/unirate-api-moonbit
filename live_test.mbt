// Live tests against the real API. They only run when UNIRATE_API_KEY is set,
// and only touch free-tier endpoints (rates, convert, currencies, VAT).

///|
fn live_client() -> @unirate.Client? {
  match @env.get_env_var("UNIRATE_API_KEY") {
    Some(k) if k != "" => Some(@unirate.Client::new(k))
    _ => None
  }
}

///|
async test "live: rates, convert, currencies, VAT" {
  guard live_client() is Some(c) else { return }
  let eur = c.get_rate("EUR")
  assert_true(eur > 0.0)
  let all = c.get_rates(base="EUR")
  assert_true(all.contains("USD"))
  let converted = c.convert("JPY", amount=10.0)
  assert_true(converted > 0.0)
  let codes = c.get_supported_currencies()
  assert_true(codes.contains("GBP"))
  let de = c.get_vat_rate("de")
  assert_eq(de.country_code, "DE")
  assert_true(c.get_vat_rates().length() > 10)
}

///|
async test "live: a bad key raises Authentication" {
  guard live_client() is Some(_) else { return }
  let bad = @unirate.Client::new("invalid-key-for-test")
  let r = try {
    let _ = bad.get_rate("EUR")
    "no error"
  } catch {
    @unirate.Authentication(_) => "auth"
    e => "other: \{e}"
  }
  assert_eq(r, "auth")
}
