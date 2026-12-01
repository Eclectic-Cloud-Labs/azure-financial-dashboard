# Dynatrace on Findash

Findash had no working observability: the Azure Monitor SDK started fine in the API pod, but nothing reached Application Insights. I deployed Dynatrace on the AKS cluster to get full visibility with no changes to application code.

Result: distributed traces across APIM, Entra ID and Azure OpenAI, a DQL Notebook, a service health dashboard, and a real incident traced to the exact line of code.

![Dashboard](../../docs/dashboard.png)

## RESULTS FOR FINDASH
1. The Azure OpenAI call is about 84% of AI endpoint latency (7.12 of 8.49 seconds in one trace).

2. Almost a second of every request goes to fetching Entra ID signing keys and tokens again. Caching them would remove most of it.

3. SQL is not traced because the Python agent has no pyodbc sensor that I could find.

4. The 403s on configmaps and secrets are expected. The monitoring tool does not need to read my secrets, so it cannot.

## What I did
Installed the Dynatrace Operator with Helm, deployed OneAgent and ActiveGate through a DynaKube, enabled Python and GenAI OpenAI monitoring, and built a DQL Notebook and dashboard. Exports: [DynaKube](./dynakube.yaml), [Notebook](./Findash%20Observability%20Notebook%20-%20Dynatrace.json), [Dashboard](./Dashboard.json).

## Problems I hit
1. Pods would not schedule. My single node was at 98% of its CPU requests. Kubernetes schedules on requests, not live usage, so I had to scale the node pool to 3.

2. The DynaKube was rejected because no agent image source was set. I searched the error and added the public registry annotation. 

3. Removing the redundant CSI driver (390m of CPU per node) failed because AKS had already claimed one of the Dynatrace webhook's settings. I reran the upgrade with force conflicts, because AKS automatically puts its protection back.

4. About 12 seconds of every AI request were missing from traces. I traced it to the Azure OpenAI call and enabled the opt in GenAI sensor.


## Incident: content filter error returned as a 500
The intial GET /advice/ask returned a 500. The trace showed Azure OpenAI returned a 400 because the prompt violated its content policy. My code did not handle that error at main.py line 90, so a user input problem became a server error.

Fix: catch the content filter error and return a 4xx asking the user to rephrase. 

![Incident trace](../../docs/incidentContentFilter.png)

I also tried breaking the app by removing the API's Azure OpenAI role. Calls kept working for more than 15 minutes because Azure permission removals are not immediate, so I just ended up restoring it.

## App Insights root cause
Found from the code and infrastructure afterwards, not verified live. My own hardening disabled local auth on App Insights, but the API's identity had no Monitoring Metrics Publisher role and sent no credential, so every export was rejected. The Function App worked because it used Entra auth from the start. FastAPI was also imported before the monitor was configured, which would have left request tracing empty.

Fix: the role is now in Bicep. Remaining: pass a credential to configure_azure_monitor and call it before importing FastAPI.

## How it works
1. Helm installs the Operator and webhook.
2. DynaKube tells the Operator to create OneAgent on every node and ActiveGate as the gateway to Dynatrace.
3. When the API pod starts, the webhook adds an init container and mounts the agent image.
4. LD_PRELOAD loads the agent into the Python process, so no code changes are needed.
5. Traces flow through ActiveGate, tagged with cluster, namespace, deployment and pod.

## Screenshots
Traced operations
![Traced operations](../../docs/tracedOperations.png)

Requests per endpoint
![Requests per endpoint](../../docs/reqPerEndpoint.png)

Latency per endpoint (p50 and p95)
![Latency per endpoint](../../docs/latPerEndpoint.png)

Failure rate per endpoint
![Failure rate](../../docs/failureRate.png)

The DQL behind each one is in the Notebook export.


## Sources
1. [Dynatrace: Full stack observability on Kubernetes](https://docs.dynatrace.com/docs/ingest-from/setup-on-k8s/deployment/full-stack-observability)
2. [Dynatrace: DynaKube parameters](https://docs.dynatrace.com/docs/ingest-from/setup-on-k8s/reference/dynakube-parameters#api-versions--v1beta5)
3. [Dynatrace: Code modules delivery modes](https://docs.dynatrace.com/docs/ingest-from/setup-on-k8s/reference/code-modules-delivery-modes)
4. [Dynatrace: Python technology support](https://docs.dynatrace.com/docs/ingest-from/technology-support/application-software/python)
5. [Helm: helm upgrade](https://blog.helm.sh/docs/helm/helm_upgrade)
6. [Microsoft: Entra authentication for Application Insights](https://learn.microsoft.com/azure/azure-monitor/app/azure-ad-authentication)
7. [Microsoft: Troubleshoot OpenTelemetry issues in Python](https://learn.microsoft.com/en-us/troubleshoot/azure/azure-monitor/app-insights/telemetry/opentelemetry-troubleshooting-python)
