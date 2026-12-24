import 'package:flutter_test/flutter_test.dart';
import 'package:milanac/core/errors.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show PostgrestException, StorageException;

void main() {
  test('limite della tabella superato: il messaggio è in italiano, non quello '
      'grezzo di Postgres', () {
    const check = PostgrestException(
      message:
          'new row for relation "tournaments" violates check constraint '
          '"tournaments_name_check"',
      code: '23514',
    );
    expect(
      friendlyError(check, action: 'Salvataggio non riuscito'),
      'Salvataggio non riuscito: un campo è troppo lungo o non valido.',
    );
    // Anche un testo troppo lungo per la colonna e un numero fuori misura.
    for (final code in ['22001', '22003']) {
      expect(
        friendlyError(
          PostgrestException(message: 'value too long', code: code),
        ),
        'Operazione non riuscita: un campo è troppo lungo o non valido.',
      );
    }
    // Le regole del database che parlano già italiano restano come sono.
    expect(
      friendlyError(
        const PostgrestException(
          message: 'Il bonus va da +1 a +5',
          code: 'P0001',
        ),
      ),
      'Il bonus va da +1 a +5',
    );
  });

  test('riferimento a un dato che non c\'è più: niente messaggio grezzo', () {
    const fk = PostgrestException(
      message:
          'insert or update on table "matches" violates foreign key constraint '
          '"matches_goalkeeper_id_fkey"',
      code: '23503',
    );
    expect(
      friendlyError(fk, action: 'Salvataggio non riuscito'),
      'Salvataggio non riuscito: un elemento collegato non esiste più o è '
      'ancora in uso. Aggiorna e riprova.',
    );
  });

  test('foto rifiutata dal server: il motivo è in italiano', () {
    expect(
      friendlyError(
        const StorageException(
          'new row violates row-level security policy',
          statusCode: '403',
        ),
        action: 'Foto non caricata',
      ),
      'Foto non caricata: non hai il permesso.',
    );
    // Il testo di avatar_upload_ok (0053) si legge di seguito.
    expect(
      friendlyError(
        const StorageException(
          'hai caricato troppe foto in poco tempo. Riprova domani',
          statusCode: '500',
        ),
        action: 'Foto non caricata',
      ),
      'Foto non caricata: hai caricato troppe foto in poco tempo. Riprova domani',
    );
  });
}
