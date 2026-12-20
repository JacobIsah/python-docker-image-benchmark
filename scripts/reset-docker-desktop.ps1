# Windows: restart a stuck Docker Desktop.
# Fixes "initializing Inference manager ... dockerInference" crashes at startup by
# removing the stale socket file. This force-quits Docker Desktop and shuts down WSL.
Stop-Process -Name 'Docker Desktop','com.docker.backend' -Force -ErrorAction SilentlyContinue
wsl --shutdown
Remove-Item -Force -ErrorAction SilentlyContinue (Join-Path $env:LOCALAPPDATA 'Docker\run\dockerInference')
Start-Process (Join-Path $env:ProgramFiles 'Docker\Docker\Docker Desktop.exe')
for ($i = 0; $i -lt 36; $i++) {
    docker version -f '{{.Server.Version}}' 2>$null
    if ($LASTEXITCODE -eq 0) { break }
    Start-Sleep 5
}
