removed {
  from = azurerm_dns_zone.red_proof

  lifecycle {
    destroy = false
  }
}
