# ICS of Finnly

There's a calendar I follow, available on FinnlyConnect. I want to view it in my calendar software of choice, but FinnlyConnect does not provide a nice .ics to subscribe to. Hence ICS of Finnly.

Deploy it with `tofu apply` in [`iac/`](iac/), after a one-time `tofu init`, configured by setting the variables declared in [`iac/variables.tf`](iac/variables.tf). The output `ics_url` points at the calendar feed to subscribe to.
