=begin pod

=head1 Overview

HTTP and HTTPS location implementation for Qwiratry.

This module registers itself for both C<http://> and C<https://> URI schemes.
Source locations issue C<GET> requests and return the response body as text.
Destination locations issue C<POST> requests and return the original content
after the side effect, matching Qwiratry's file destination behavior.

HTTP redirects are delegated to L<HTTP::Tiny>. Non-success responses, including
4xx and 5xx statuses, are reported as C<X::Qwiratry::IO::LocationError>.

=end pod

use HTTP::Tiny;
use Qwiratry::Location;
use Qwiratry::Location::Base;
use X::Qwiratry;

Qwiratry::Location.register-schemes(:backend<HTTP>, :schemes<http https>);

class Qwiratry::Location::HTTP::Client {
	has HTTP::Tiny:D $.user-agent = HTTP::Tiny.new(
		:agent('Qwiratry-Location-HTTP/0.0.1 Raku'),
		:!keep-alive,
		:max-redirect(5),
	);

	method get-text(Str:D $location --> Str:D) {
		my %response = self!request-location('GET', $location, :operator-type<SourceOperator>);
		self!response-content(%response)
	}

	method post(Str:D $location, Mu $content --> Nil) {
		self!request-location(
			'POST',
			$location,
			:operator-type<DestinationOperator>,
			:has-content,
			:content(self!normalized-request-content($content)),
		);
		Nil
	}

	method !request-location(
		Str:D $method,
		Str:D $location,
		Str:D :$operator-type!,
		Bool:D :$has-content = False,
		Mu :$content = Nil,
		--> Hash:D
	) {
		my %request-args;
		%request-args<content> = $content if $has-content;

		my %response;
		try {
			%response = $!user-agent.request($method, $location, |%request-args);
			CATCH {
				default {
					self!location-error(
						$location,
						.message || .gist,
						$operator-type,
						:message("HTTP $method request failed for $location"),
					);
				}
			}
		}

		unless %response<success> {
			my $status = %response<status> // 'unknown';
			my $phrase = %response<reason> // self!response-content(%response);
			self!location-error(
				$location,
				"HTTP $status $phrase",
				$operator-type,
				:message("HTTP $method request failed for $location"),
			);
		}

		%response
	}

	method !location-error(
		Str:D $location,
		Str:D $reason,
		Str:D $operator-type,
		Str:D :$message = "HTTP request failed for $location",
	) {
		X::Qwiratry::IO::LocationError.new(
			:$message,
			:$location,
			:$reason,
			:$operator-type,
		).throw;
	}

	method !response-content(%response --> Str:D) {
		return '' unless %response<content>:exists && %response<content>.defined;

		my $content = %response<content>;
		$content ~~ Blob ?? $content.decode !! ~$content
	}

	method !normalized-request-content(Mu $content --> Mu) {
		return $content if $content ~~ Blob;
		return $content if $content ~~ Str;
		return $content if $content ~~ Numeric;
		return $content if $content ~~ Hash;
		return $content if $content ~~ Callable;
		~$content
	}
}

my Qwiratry::Location::HTTP::Client $default-client .= new;

role Qwiratry::Location::HTTP::UsesClient {
	has Qwiratry::Location::HTTP::Client $.client = $default-client;
}

class Qwiratry::Location::HTTP::Source is Qwiratry::Location::Base::Source does Qwiratry::Location::HTTP::UsesClient {

	=begin pod

	=head1 Methods

	=head2 C<read(Str $location)>

	Issue a C<GET> request for C<$location> and return the response body as text.

	=end pod
	method read(Str $location --> Str) {
		$!client.get-text($location)
	}
}

class Qwiratry::Location::HTTP::Destination is Qwiratry::Location::Base::Destination does Qwiratry::Location::HTTP::UsesClient {

	=begin pod

	=head2 C<write(Str $location, Mu $content)>

	Issue a C<POST> request to C<$location> with C<$content> as the request body
	and return the original content.

	=end pod
	method write(Str $location, Mu $content --> Mu) {
		$!client.post($location, $content);
		$content
	}
}