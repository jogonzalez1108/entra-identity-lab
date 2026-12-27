// Phase 4: budget first, then the smallest set of resources that proves the point.
targetScope = 'subscription'

@description('Region. Student subscriptions may allow only some regions.')
param location string = 'eastus2'
param resourceGroupName string = 'rg-identity-lab'
@description('Email that receives the budget alerts. Pass it at deployment time; do not commit it.')
param alertEmail string
@description('First day of the current month, yyyy-MM-01.')
param budgetStartDate string
@description('Monthly budget in the billing currency. Alerts only: a budget does not stop resources.')
param monthlyBudget int = 5
@description('Object ID of the person who writes the demo secret.')
param operatorObjectId string

resource budget 'Microsoft.Consumption/budgets@2023-11-01' = {
  name: 'identity-lab-budget'
  properties: {
    category: 'Cost'
    amount: monthlyBudget
    timeGrain: 'Monthly'
    timePeriod: { startDate: budgetStartDate }
    notifications: {
      actual50: {
        enabled: true
        operator: 'GreaterThanOrEqualTo'
        threshold: 50
        thresholdType: 'Actual'
        contactEmails: [alertEmail]
      }
      forecast100: {
        enabled: true
        operator: 'GreaterThanOrEqualTo'
        threshold: 100
        thresholdType: 'Forecasted'
        contactEmails: [alertEmail]
      }
    }
  }
}

resource rg 'Microsoft.Resources/resourceGroups@2024-03-01' = {
  name: resourceGroupName
  location: location
  tags: { project: 'entra-identity-lab', disposable: 'true' }
  dependsOn: [budget]
}

module lab 'resources.bicep' = {
  name: 'identity-lab-resources'
  scope: rg
  params: {
    location: location
    operatorObjectId: operatorObjectId
  }
}

output keyVaultName string = lab.outputs.keyVaultName
output automationAccountName string = lab.outputs.automationAccountName
output workspaceName string = lab.outputs.workspaceName
