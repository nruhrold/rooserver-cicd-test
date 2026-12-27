#!/usr/bin/env bash
# Creates a minimal Blazor + Radzen app, plus its Docker, compose and deploy files.
# Run it from the root of the repo, inside a GitHub Codespace.
set -euo pipefail

# Codespaces sets GITHUB_REPOSITORY to "owner/repo". Image names must be lowercase.
IMAGE="ghcr.io/$(echo "${GITHUB_REPOSITORY:?Run this in a Codespace}" | tr 'A-Z' 'a-z')"
mkdir -p .github/workflows

cat > MyApp.csproj <<'EOF'
<Project Sdk="Microsoft.NET.Sdk.Web">
  <PropertyGroup>
    <TargetFramework>net10.0</TargetFramework>
    <Nullable>enable</Nullable>
    <ImplicitUsings>enable</ImplicitUsings>
  </PropertyGroup>
  <ItemGroup>
    <PackageReference Include="Radzen.Blazor" Version="11.*" />
  </ItemGroup>
</Project>
EOF

cat > Program.cs <<'EOF'
using MyApp;
using Radzen;

var builder = WebApplication.CreateBuilder(args);
builder.Services.AddRazorComponents().AddInteractiveServerComponents();
builder.Services.AddRadzenComponents();

var app = builder.Build();
app.UseAntiforgery();
app.MapStaticAssets();
app.MapRazorComponents<App>().AddInteractiveServerRenderMode();
app.Run();
EOF

cat > _Imports.razor <<'EOF'
@using Microsoft.AspNetCore.Components.Web
@using static Microsoft.AspNetCore.Components.Web.RenderMode
@using Radzen
@using Radzen.Blazor
EOF

cat > App.razor <<'EOF'
<!DOCTYPE html>
<html lang="en">
<head>
    <meta charset="utf-8" />
    <meta name="viewport" content="width=device-width, initial-scale=1" />
    <base href="/" />
    <title>MyApp</title>
    <RadzenTheme Theme="standard" />
</head>
<body>
    <Home @rendermode="InteractiveServer" />
    <script src="_framework/blazor.web.js"></script>
    <script src="_content/Radzen.Blazor/Radzen.Blazor.min.js"></script>
</body>
</html>
EOF

cat > Home.razor <<'EOF'
@page "/"

<RadzenStack Gap="1rem" Style="max-width: 480px; margin: 2rem auto; padding: 0 1rem;">
    <RadzenCard>
        <RadzenText TextStyle="TextStyle.H5">It works!</RadzenText>
        <RadzenText>Button pressed @count times.</RadzenText>
        <RadzenButton Text="Press me" Click="@(() => count++)" />
    </RadzenCard>
</RadzenStack>

@code {
    int count;
}
EOF

cat > Dockerfile <<'EOF'
FROM mcr.microsoft.com/dotnet/sdk:10.0 AS build
WORKDIR /src
COPY . .
RUN dotnet publish MyApp.csproj -c Release -o /app

FROM mcr.microsoft.com/dotnet/aspnet:10.0
WORKDIR /app
COPY --from=build /app .
USER $APP_UID
ENTRYPOINT ["dotnet", "MyApp.dll"]
EOF

printf 'bin/\nobj/\n' > .gitignore
printf 'bin/\nobj/\n.git/\n' > .dockerignore

cat > compose.yaml <<'EOF'
services:
  myapp:
    image: __IMAGE__:${IMAGE_TAG:-latest}
    pull_policy: always
    restart: unless-stopped
    expose: ["8080"]
    networks: [dokploy-network]
networks:
  dokploy-network:
    external: true
EOF

cat > .github/workflows/deploy.yml <<'EOF'
name: deploy
on:
  push:
    branches: [main]
  workflow_dispatch:
permissions:
  contents: read
  packages: write
env:
  IMAGE: __IMAGE__
jobs:
  deploy:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v6
      - name: Build and push
        run: |
          echo "${{ secrets.GITHUB_TOKEN }}" | docker login ghcr.io -u ${{ github.actor }} --password-stdin
          docker build -t $IMAGE:latest -t $IMAGE:${{ github.sha }} .
          docker push --all-tags $IMAGE
      - uses: tailscale/github-action@v4
        with:
          oauth-client-id: ${{ secrets.TS_OAUTH_CLIENT_ID }}
          oauth-secret: ${{ secrets.TS_OAUTH_SECRET }}
          tags: tag:ci
          ping: ${{ secrets.SERVER_TS_IP }}
      - name: Deploy
        run: |
          curl -fsS -X POST "http://${{ secrets.SERVER_TS_IP }}:3000/api/compose.deploy" \
            -H "x-api-key: ${{ secrets.DOKPLOY_API_KEY }}" \
            -H "Content-Type: application/json" \
            -d '{"composeId":"${{ secrets.COMPOSE_ID }}"}'
EOF

sed -i "s|__IMAGE__|$IMAGE|" compose.yaml .github/workflows/deploy.yml

git add -A
git commit -m "Minimal Blazor + Radzen prototype"
git push
echo "Done. Watch the Actions tab in your repo."
