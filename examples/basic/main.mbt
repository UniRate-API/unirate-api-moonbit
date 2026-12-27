///|
/// Run with: UNIRATE_API_KEY=... moon run --target native examples/basic
async fn main {
  guard @env.get_env_var("UNIRATE_API_KEY") is Some(key) else {
    println("Set UNIRATE_API_KEY (free key at https://unirateapi.com)")
    return
  }
  let client = @unirate.Client::new(key)
  let eur = client.get_rate("EUR")
  println("1 USD = \{eur} EUR")
  let yen = client.convert("JPY", amount=100.0, base="EUR")
  println("100 EUR = \{yen} JPY")
  let codes = client.get_supported_currencies()
  println("\{codes.length()} currencies supported")
}
