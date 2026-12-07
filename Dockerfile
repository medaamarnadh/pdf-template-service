# ---- Portal (React) ----
FROM node:22-alpine AS portal
WORKDIR /portal
COPY portal/package*.json ./
RUN npm ci
COPY portal/ .
RUN npm run build

# ---- API (.NET) ----
FROM mcr.microsoft.com/dotnet/sdk:10.0 AS build
WORKDIR /src
COPY PdfFillPoc.slnx .
COPY src/PdfFill.Api/PdfFill.Api.csproj src/PdfFill.Api/
COPY tests/PdfFill.Api.Tests/PdfFill.Api.Tests.csproj tests/PdfFill.Api.Tests/
RUN dotnet restore
COPY . .
# Restore ran above only to warm the package cache as a cacheable layer. test and publish deliberately
# restore again rather than passing --no-restore: that flag asserts the earlier restore output still
# matches the tree brought in by `COPY . .`, and a publish failing on a package restore had already
# resolved is very hard to diagnose. The packages are cached, so this costs re-evaluation, not downloads.
RUN dotnet test -c Release
RUN dotnet publish src/PdfFill.Api/PdfFill.Api.csproj -c Release -o /app

# ---- Runtime: one container serves the API and the portal ----
FROM mcr.microsoft.com/dotnet/aspnet:10.0
WORKDIR /app
# The aspnet runtime image ships no curl, and the deploy compose files health-check with it.
# Without this the check exits 127 and the container is reported unhealthy however well it serves.
RUN apt-get update && apt-get install -y --no-install-recommends curl && rm -rf /var/lib/apt/lists/*
COPY --from=build /app .
COPY --from=portal /portal/dist ./wwwroot
ENV ASPNETCORE_URLS=http://+:8080 \
    Database__File=/data/poc.db \
    Database__RecreateOnStartup=false
VOLUME ["/data"]
EXPOSE 8080
USER $APP_UID
ENTRYPOINT ["dotnet", "PdfFill.Api.dll"]
