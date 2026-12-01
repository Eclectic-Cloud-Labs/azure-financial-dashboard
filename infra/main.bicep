targetScope = 'subscription'

param name string
param location string 

// Cost Params
param budgetName string 
param budgetAmount int
param contactEmails string[]
param startDate string

// storage params
param storageName string
param storageLocation string
param funcStorageName string

// KeyVault Params
param keyVaultName string
param secretName string
@secure()
param apimAksSharedKeyValue string = ''

// sql server params
param sqlServerName string 
param sqlDatabaseName string
param firewallName string
param sqlLocation string

// function app params
param functionAppName string
param planName string
param funcAppLocation string
param applicationInsightsName string = 'applicationInsights'


// acr params
param acrName string
param acrSkuName string

// aks params
param dnsPrefix string
param clusterName string

// pod identiy params
param podIdentity string

// AI params
param aiName string
param aiModel string
param aiVersion string
param aiCdn string
param aiModelDeploymentName string
param aiCapacity int

// APIM
param apimName string
param aksIngressHost string
param entraTenantId string
param apiAppClientId string

// swa
param swaName string



resource newRG 'Microsoft.Resources/resourceGroups@2025-04-01' = {
  name: name
  location: location
}

// Set up Log Analytics in RG
// (infra\modules\observability\loganalytics.bicep)
module logAnalytics './modules/observability/loganalytics.bicep' = {
  name: 'gurbosAnalytics'
  scope: resourceGroup(newRG.name)
  params:{
    name: 'gurbosAnalytics'
    location: location
  }
}

// Set up Cost in RG (not subscription)
// (infra\modules\Cost\budget.bicep)
module cost 'modules/Cost/budget.bicep' = {
  name: budgetName
  scope: resourceGroup(newRG.name)
  params: {
    budgetName: budgetName
    budgetAmount: budgetAmount
    contactEmails: contactEmails
    startDate: startDate
  }
}

// Create ADLS Gen2 with Medallion containers
module storageAccount 'modules/data/storage.bicep' = {
  name: storageName
  scope: resourceGroup(newRG.name)
  params:{
    storageName: storageName
    storageLocation: storageLocation
    funcStorageName: funcStorageName
    location: location
  }
}

module sqlServer 'modules/data/sql.bicep' = {
  name: sqlServerName
  scope: resourceGroup(newRG.name)
  params:{
    sqlServerName: sqlServerName
    sqlLocation: sqlLocation
    sqlDatabaseName: sqlDatabaseName
    firewallName: firewallName
  }
}

module vault 'modules/security/keyvault.bicep' = {
  name: keyVaultName
  scope: resourceGroup(newRG.name)
  params: {
    keyVaultName: keyVaultName
    keyVaultLocation: location
    secretName: secretName
    funcStorageName: funcStorageName
    apimAksSharedKeyValue: apimAksSharedKeyValue
    podIdentityPrincipalId: userAsgIdentity.outputs.principalId
  }
  dependsOn: [
    storageAccount
  ]
}

module functionApp 'modules/compute/functionapp.bicep' = {
  name: functionAppName
  scope: resourceGroup(newRG.name)
  params:{
    functionAppName: functionAppName
    planName: planName
    funcStorageName: funcStorageName
    location: funcAppLocation
    storageName: storageName
    applicationInsightsName: applicationInsightsName
    logAnalyticsName: logAnalytics.name
    keyVaultName: keyVaultName
    // API pod identity needs Monitoring Metrics Publisher to send telemetry, since App Insights has local auth disabled
    podIdentityPrincipalId: userAsgIdentity.outputs.principalId
  }
  dependsOn: [
    // ADLS Storage because FunctionApp MI needs access to this from role asg 
    storageAccount
  ]
}

module acr 'modules/platform/acr.bicep' ={
  name: acrName
  scope: resourceGroup(newRG.name)
  params: {
    acrName: acrName
    location: location
    acrSkuName: acrSkuName
  }
}

module aks 'modules/platform/aks.bicep' = { 
  name: clusterName
  scope: resourceGroup(newRG.name)
  params: {
      dnsPrefix: dnsPrefix
      clusterName: clusterName
      location: location
      acrName: acrName
  }
}

module userAsgIdentity 'modules/security/workloadidentity.bicep' = {
  name: podIdentity
  scope: resourceGroup(newRG.name)
  params:{
    podIdentity: podIdentity
    location:location
    aksOidcIssuerUrl: aks.outputs.oidcIssuerUrl
  }
}

module ai './modules/ai/openai.bicep' = {
  name: aiName
  scope: resourceGroup(newRG.name)
  params: {
    aiName: aiName
    location: location
    model: aiModel
    modelversion: aiVersion
    customDomainName: aiCdn
    modeldeploymentname: aiModelDeploymentName
    capacity: aiCapacity
    podIdentityPrincipalId: userAsgIdentity.outputs.principalId
  }
}

module apim 'modules/gateway/apim.bicep' = {
  name: apimName
  scope: resourceGroup(newRG.name)
  params: {
    apimName: apimName
    location: location
    publisherEmail: 'gurvir-k@hotmail.com'
    publisherName: 'turbo'
    aksIngressHost: aksIngressHost
    entraTenantId: entraTenantId
    apiAppClientId: apiAppClientId
    keyVaultName: keyVaultName
    apimAksSharedKeySecretUri: vault.outputs.apimAksSharedKeySecretUri
  }
}

module defender 'modules/security/defender.bicep' = {
  name: 'defenderCspm'
}

module swa 'modules/compute/staticwebapp.bicep' = {
  name: swaName
  scope: resourceGroup(newRG.name)
  params: {
    swaName: swaName
  }
}

// CLI Deployment CMD (--parameters value depends on prod or dev env)
// az deployment sub create  --location eastus --template-file "azure-financial-dashboard\infra\main.bicep" --parameters "azure-financial-dashboard\infra\main.dev.bicepparam"
