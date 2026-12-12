$hostName = 'gyvrgmpwaebbbcmvvhix.supabase.co'
$port = 5432

try {
    $c = New-Object System.Net.Sockets.TcpClient
    $c.Connect($hostName, $port)
    Write-Output "PORT_OPEN: $hostName : $port"
    $c.Close()
}
catch {
    Write-Output "PORT_CLOSED: $hostName : $port — $($_.Exception.Message)"
}
