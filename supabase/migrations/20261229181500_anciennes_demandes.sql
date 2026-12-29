-- Anciennes demandes reprises : numéro ANC-001, ANC-002… sans toucher à la suite DA-année-numéro.
alter table public.da_demandes drop constraint da_demandes_numero_check;
alter table public.da_demandes add constraint da_demandes_numero_check
  check (numero ~ '^(DA-\d{4}|ANC)-\d{3,}$');
