-- Gesichter erkennt der Server auch ohne KI-Dienst. Darum ein eigener Stand für Gesichter,
-- getrennt vom Stand der übrigen KI-Arbeit (Suche in Worten, Text im Bild).
alter table medium
  add column gesicht_status text not null default 'offen' check (gesicht_status in ('offen', 'fertig', 'fehler'));

-- Was der KI-Dienst schon angeschaut hat, hat auch seine Gesichter
update medium set gesicht_status = 'fertig' where ki_status = 'fertig';

create index medium_gesicht_offen on medium(aufgenommen_am desc) where gesicht_status = 'offen';
